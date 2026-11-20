import Foundation

// Search contexts and database sources (specification sections 9.1 and 9.2).

extension SearchService {
    /// One service per context; ready on return, and the scan strategy touches no disk.
    ///
    /// Memory sources are projected and tokenized before the initializer returns, unless an
    /// indexed context finds the file it persisted and the file's quick fingerprint matches the
    /// items: the file is then memory-mapped and answers queries on return, and the full content
    /// digest it carries is verified in the background, where an edit the quick fingerprint
    /// cannot see is indexed again and swapped in. Database sources are read through an
    /// asynchronous boundary, so they load in the background, in pages, never blocking a query on
    /// what is already there. ``waitUntilReady()`` returns once every source has been read, the
    /// digest of an adopted file has been verified and any rebuild it called for has landed.
    public init(
        context: SearchContext<Schema>,
        semantic: (any SemanticSearching)? = nil,
        profile: RankingProfile = .default,
        signals: SignalProviders = .none,
        configuration: SearchEngineConfiguration = .default
    ) {
        let prepared = Self.prepare(context, semantic: semantic, profile: profile, signals: signals, configuration: configuration)
        self.init(setup: prepared.setup)
        let embeddings = prepared.embeddings
        let persist = prepared.needsPersistence
        let storedDigest = prepared.storedDigest
        guard !embeddings.isEmpty || persist || storedDigest != nil || !prepared.setup.databaseSources.isEmpty else { return }
        // Index loading is the one place a detached task is used.
        Task.detached(priority: .utility) { [weak self] in
            await self?.finishSetup(embeddings: embeddings, persist: persist, storedDigest: storedDigest)
        }
    }

    /// Wholesale replacement of the context's memory items; cheap at scan size.
    public func replace<Item: Searchable>(items: [Item]) async where Item.Kind == Schema.Kind {
        await replaceMemory(items.map(AnySearchable.init))
    }

    /// The specification's spelling, where the runtime supports constrained existentials.
    @available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
    @_disfavoredOverload
    public func replace(items: [any Searchable<Schema.Kind>]) async {
        await replaceMemory(items.map { AnySearchable($0) })
    }

    /// Re-reads every source on demand.
    public func refresh() async {
        await rebuild()
    }

    /// Returns once every source of the context has been read.
    public func waitUntilReady() async {
        if isReady { return }
        await withCheckedContinuation { continuation in
            readyWaiters.append(continuation)
        }
    }

    /// Writes the index to the context's storage now. Called at sync time by hosts that want
    /// the index to commit with their data; the service also persists on its own after changes.
    public func persist() async {
        persistTask?.cancel()
        // A commit the host made just before calling may still be on its way through the change
        // stream: wait until no change has arrived for two short windows and the processor has
        // applied what did (a second at most), so the saved index holds the rows as they were
        // synced.
        var seen = changesReceived
        var quiet = 0
        let deadline = DispatchTime.now().uptimeNanoseconds &+ 1_000_000_000
        while quiet < 2, DispatchTime.now().uptimeNanoseconds < deadline {
            try? await Task.sleep(nanoseconds: 25_000_000)
            while let processor = changeProcessor {
                await processor.value
            }
            if changesReceived == seen {
                quiet += 1
            } else {
                quiet = 0
                seen = changesReceived
            }
        }
        await persistIndex()
    }

    /// `true` when the context is served by the scan strategy.
    public var usesScanStrategy: Bool { storage.isScan }

    // MARK: Setup

    struct Prepared {
        var setup: Setup
        var embeddings: [SearchableID: [Float]]
        var needsPersistence: Bool
        /// Set when a file was adopted on its quick fingerprint: the content digest it carries,
        /// verified against the items in the background.
        var storedDigest: String? = nil
    }

    /// Everything the initializer can do synchronously: project the memory items, pick the
    /// strategy and build or memory-map the index.
    static func prepare(
        _ context: SearchContext<Schema>,
        semantic: (any SemanticSearching)?,
        profile: RankingProfile,
        signals: SignalProviders,
        configuration: SearchEngineConfiguration
    ) -> Prepared {
        var configuration = configuration
        if let locale = context.locale {
            configuration.locale = locale
            configuration.followsSystemLocale = false
        }
        let languages = ResolvedLanguages(locale: configuration.locale, configuration: configuration)
        let reporter = DiagnosticReporter(configuration)

        var databaseSources: [DatabaseSource] = []
        for source in context.sources {
            if case .database(let connection, let tables) = source {
                databaseSources.append(DatabaseSource(connection: connection, tables: tables))
            }
        }
        let hasDatabase = !databaseSources.isEmpty
        let items = lastOccurrences(context.memoryItems, reporter: reporter)
        let wantsIndex: Bool
        switch context.strategy {
        case .scan: wantsIndex = false
        case .indexed: wantsIndex = true
        // The size of a context with database sources is only known once its rows are read.
        case .automatic: wantsIndex = !hasDatabase && items.count > configuration.scanThreshold
        }

        var setup = Setup(
            contextID: context.id,
            semantic: semantic,
            reranker: nil,
            signals: signals,
            profile: profile,
            configuration: configuration,
            languages: languages,
            storage: .scan(ScanEngine(documents: [], vectorDimensions: semantic?.dimensions)),
            strategy: context.strategy,
            indexStorage: context.indexStorage,
            localizedStrings: context.localizedStrings,
            databaseSources: databaseSources,
            memoryItems: items,
            isReady: !hasDatabase
        )
        // Only an index kept in a file of its own is checked against the items at the next launch.
        var persistsToFile = false
        if case .files = context.indexStorage { persistsToFile = wantsIndex && !hasDatabase }
        let metadata = indexMetadata(languages: languages, semantic: semantic, fingerprint: "")

        // An indexed context persists under its own file. A file written for the same languages
        // and model whose quick fingerprint (count, ids, kinds, text and title lengths, dates)
        // matches the items is memory-mapped and answers queries on return, projection and
        // tokenization skipped; the full content digest it carries is verified in the background
        // (`finishSetup`), where an edit the quick fingerprint cannot see is indexed again and
        // swapped in, as a database context reconciles its rows after adopting a persisted index.
        if persistsToFile, case .files(let directory) = context.indexStorage,
           let data = try? FileIO.map(indexFileURL(in: directory, contextID: context.id)),
           let segment = try? IndexSegment(data: data),
           (try? LexicalIndex.validate(segment, expecting: metadata)) != nil,
           let stored = segment.metadata,
           let digest = ContentDigest.digestPart(of: stored.contentFingerprint),
           ContentDigest.quickPart(of: stored.contentFingerprint) == ContentDigest.quickFingerprint(of: items) {
            reportUnknownFilterRecords(segment.filters, reporter: reporter)
            setup.storage = .indexed(LexicalIndex(segment: segment, metadata: stored, mapped: true))
            // Ready once the digest is verified and any rebuild it calls for has landed.
            setup.isReady = false
            var embeddings: [SearchableID: [Float]] = [:]
            if semantic != nil {
                for item in items {
                    if let embedding = (item.base as? any EmbeddableSearchable)?.embedding { embeddings[item.searchID] = embedding }
                }
            }
            return Prepared(setup: setup, embeddings: embeddings, needsPersistence: false, storedDigest: digest)
        }

        let projection = project(items, languages: languages, reporter: reporter, vectorDimensions: semantic?.dimensions)
        if wantsIndex {
            let data = SegmentBuilder.build([DocumentTokenizer.tokenize(projection.documents)], metadata: metadata)
            setup.storage = .indexed(LexicalIndex(segment: try? IndexSegment(data: data), metadata: metadata))
            let persists: Bool
            if case .inMemory = context.indexStorage { persists = false } else { persists = !hasDatabase }
            return Prepared(setup: setup, embeddings: projection.embeddings, needsPersistence: persists)
        }
        setup.scanEmbeddings = projection.embeddings
        setup.storage = .scan(ScanEngine(documents: projection.documents, embeddings: projection.embeddings, vectorDimensions: semantic?.dimensions))
        return Prepared(setup: setup, embeddings: projection.embeddings, needsPersistence: false)
    }

    func finishSetup(embeddings: [SearchableID: [Float]], persist: Bool, storedDigest: String?) async {
        // `upsertVectors` hands nothing over while the storage is a scan (section 9.1 rule 4).
        await upsertVectors(embeddings)
        if let storedDigest {
            await verifyAdoptedFile(expecting: storedDigest)
        } else if !databaseSources.isEmpty {
            // Subscribe before the first read: a commit that lands while the rows are being read
            // must not be lost. Its change is applied once the load is in.
            startChangeObservers()
            await rebuild(adoptingPersistedIndex: true)
        } else if persist {
            await persistIndex()
        }
    }

    /// The file adopted at `init` on its quick fingerprint, checked against the full content
    /// digest of the items, computed off the actor in parallel slices. A match leaves the index as
    /// it is; a mismatch (an edit that kept every count, id and length) is reported and the items
    /// are projected again and swapped in, as a database context reconciles its rows after
    /// adopting a persisted index. Either way the service is ready afterwards.
    private func verifyAdoptedFile(expecting storedDigest: String) async {
        let digest = await ContentDigest.digest(of: memoryItems)
        if !Task.isCancelled, digest == storedDigest {
            markReady()
            return
        }
        reporter.report(.indexDiscarded(reason: "content changed since the index was written; the items were indexed again"))
        await rebuild()
    }

    static func indexMetadata(languages: ResolvedLanguages, semantic: (any SemanticSearching)?, fingerprint: String) -> IndexMetadata {
        IndexMetadata(
            localeTag: languages.active,
            secondaryLanguages: languages.secondary,
            includesAllLanguages: languages.includesAllLanguages,
            embeddingModelID: semantic?.modelID ?? "",
            contentFingerprint: fingerprint
        )
    }

    /// The identity of the memory items a persisted index file carries, `<quick>|<digest>`. The
    /// quick fingerprint (count, ids, kinds, UTF-8 lengths of text and title, dates) is cheap
    /// enough for the synchronous `init(context:)` and decides whether the file is adopted; the
    /// digest covers everything the projection reads (text, title, keywords, caption, recognized
    /// text, language, every localization, every filter record, `updatedAt`) and is verified in the
    /// background, so an edit the quick fingerprint cannot see is caught before
    /// ``waitUntilReady()`` returns. Both are stable across processes (nothing is seeded) and
    /// independent of the order of the items.
    static func fingerprint(of items: [AnySearchable<Schema.Kind>]) -> String {
        ContentDigest.compound(quick: ContentDigest.quickFingerprint(of: items), digest: ContentDigest.digestSequentially(of: items))
    }

    /// The quick part of ``fingerprint(of:)`` alone.
    static func quickFingerprint(of items: [AnySearchable<Schema.Kind>]) -> String {
        ContentDigest.quickFingerprint(of: items)
    }

    /// Filter records of a persisted index that this build's `Schema.Filter` does not know
    /// (section 4.1): each is logged once, under ``SearchDiagnostic/persistedIndexID``. A typed
    /// query never produces such a record, so none of them matches; only the raw escape hatch of
    /// a schema could, by equality on the record.
    static func reportUnknownFilterRecords(_ records: [FilterRecord], reporter: DiagnosticReporter) {
        for record in records where Schema.Filter(key: record.key, value: record.value) == nil {
            reporter.report(.unknownFilter(id: SearchDiagnostic.persistedIndexID, record: record))
        }
    }

    /// The file of an indexed context: keyed by its id and `projectionVersion`.
    static func indexFileURL(in directory: URL, contextID: SearchContextID) -> URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let name = contextID.rawValue.addingPercentEncoding(withAllowedCharacters: allowed) ?? "context"
        return directory.appendingPathComponent("\(name).v\(SearchDocument.projectionVersion).ztsi")
    }

    // MARK: Documents

    /// Upserts and removes in one step, under whichever strategy serves the context.
    func mutateDocuments(upserting documents: [SearchDocument], removing ids: [SearchableID]) async {
        guard !documents.isEmpty || !ids.isEmpty else { return }
        switch storage {
        case .indexed(let index):
            var metadata: IndexMetadata?
            if !indexMetadataChecked {
                // A host-owned index starts without metadata: the languages and model it is
                // mutated under are recorded, so a file the host saves is checked at load.
                indexMetadataChecked = true
                let stored = await index.metadata
                if stored.localeTag.isEmpty, stored.embeddingModelID.isEmpty {
                    metadata = Self.indexMetadata(languages: languages, semantic: semantic, fingerprint: stored.contentFingerprint)
                }
            }
            await index.mutate(upserting: documents, removing: ids, metadata: metadata)
        case .scan(let engine):
            var kept = engine.documents
            if !ids.isEmpty {
                let doomed = Set(ids)
                kept.removeAll { doomed.contains($0.id) }
            }
            let all = kept + documents
            if all.count <= LexicalIndex.inlineLimit {
                storage = .scan(ScanEngine(documents: all, embeddings: scanEmbeddings, vectorDimensions: semantic?.dimensions, session: tokenizer))
            } else {
                // Tokenizing hundreds of documents again is more than a query should wait for: the
                // engine is built off the actor and swapped in. The caller holds the mutation
                // gate, so no other mutation reads the storage meanwhile; queries keep the old one.
                let embeddings = scanEmbeddings
                let dimensions = semantic?.dimensions
                let built = await withTaskGroup(of: ScanEngine.self, returning: ScanEngine.self) { group in
                    group.addTask(priority: .utility) { ScanEngine(documents: all, embeddings: embeddings, vectorDimensions: dimensions) }
                    return await group.next() ?? ScanEngine(documents: [])
                }
                storage = .scan(built)
            }
        }
    }

    /// An `.automatic` context that outgrew the scan threshold moves to the indexed strategy.
    /// The caller holds the mutation gate, so no document changes between the snapshot the
    /// index is built from and the swap.
    func rebalanceStrategy() async {
        guard strategy == .automatic, case .scan(let engine) = storage, engine.count > configuration.scanThreshold else { return }
        let index = LexicalIndex()
        await index.replaceAll(
            with: engine.documents,
            metadata: Self.indexMetadata(languages: languages, semantic: semantic, fingerprint: "")
        )
        guard case .scan = storage else { return }
        storage = .indexed(index)
        await upsertVectors(scanEmbeddings)
    }

    private func replaceMemory(_ items: [AnySearchable<Schema.Kind>]) async {
        startObservers()
        let previous = Set(memoryPositions.keys)
        memoryItems = Self.lastOccurrences(items, reporter: reporter)
        memoryPositions = Self.positions(of: memoryItems)
        let removed = Array(previous.subtracting(memoryPositions.keys))
        journal(.replace(memoryItems, removed: removed))
        var projected = languages
        var projection = await project(memoryItems, languages: projected)
        await acquireMutationGate()
        if projected != languages {
            projected = languages
            projection = await project(memoryItems, languages: projected)
        }
        if databaseSources.isEmpty {
            scanEmbeddings = projection.embeddings
            await install(projection.documents, languages: languages)
        } else {
            for id in removed { scanEmbeddings[id] = nil }
            scanEmbeddings.merge(projection.embeddings) { _, new in new }
            await mutateDocuments(upserting: projection.documents, removing: removed)
            await rebalanceStrategy()
        }
        mutationGate.release()
        if !removed.isEmpty { await semantic?.remove(removed) }
        await upsertVectors(projection.embeddings)
        schedulePersist()
    }

    /// Puts a complete document set in place under the strategy its size calls for.
    private func install(_ documents: [SearchDocument], languages: ResolvedLanguages) async {
        let wantsIndex: Bool
        switch strategy {
        case .scan: wantsIndex = false
        case .indexed: wantsIndex = true
        case .automatic: wantsIndex = documents.count > configuration.scanThreshold
        }
        if wantsIndex {
            let metadata = Self.indexMetadata(languages: languages, semantic: semantic, fingerprint: await contentFingerprint())
            if case .indexed(let index) = storage {
                // The same actor keeps serving: the new segment is built aside and swapped in.
                await index.replaceAll(with: documents, metadata: metadata)
            } else {
                let index = LexicalIndex()
                await index.replaceAll(with: documents, metadata: metadata)
                storage = .indexed(index)
            }
        } else {
            storage = .scan(ScanEngine(documents: documents, embeddings: scanEmbeddings, vectorDimensions: semantic?.dimensions, session: tokenizer))
        }
    }

    /// The identity of the memory items a persisted index file is checked against at the next
    /// launch. Only a context that keeps its index in a file of its own needs one. Thousands of
    /// items are fingerprinted off the actor.
    private func contentFingerprint() async -> String {
        guard databaseSources.isEmpty else { return sourcesIdentity }
        guard ownsSources, case .files = indexStorage else { return "" }
        let items = memoryItems
        guard items.count >= 2_000 else { return Self.fingerprint(of: items) }
        return await ContentDigest.fingerprint(of: items)
    }

    /// The identity a database context's persisted index carries: the context id and a digest of
    /// its source declarations (tables, ids, kinds, fields and their encodings, filters,
    /// predicates, identity schemes, rowids, dates). A persisted index is adopted only by the
    /// context that wrote it, with the sources it was written for; contexts sharing a table prefix
    /// or a file therefore never serve each other's documents, and a changed declaration rebuilds.
    var sourcesIdentity: String {
        Self.sourcesIdentity(contextID: contextID, sources: databaseSources)
    }

    static func sourcesIdentity(contextID: SearchContextID, sources: [DatabaseSource]) -> String {
        var description = "context:" + contextID.rawValue
        for source in sources {
            for table in source.tables {
                description += "|table:" + table.name + ";" + table.table.template + ";" + String(describing: table.table.bindings)
                description += ";id:" + table.id.template + ";kind:" + table.kind.rawValue
                for field in table.fields {
                    description += ";field:" + field.role.rawValue + ":" + field.expression.template + ":" + String(describing: field.encoding) + ":" + (field.separator ?? "")
                }
                for filter in table.filters {
                    description += ";filter:" + filter.key + ":" + filter.expression.template + ":" + (filter.separator ?? "")
                }
                description += ";predicate:" + (table.predicate?.template ?? "") + ";updatedAt:" + (table.updatedAt?.template ?? "")
                description += ";identity:" + String(describing: table.identity) + ";rowid:" + (table.rowID?.template ?? "")
            }
        }
        return "sources-" + String(ContentDigest.finalize(fnv1a(description)), radix: 16)
    }

    /// The memory items whose projection can depend on the locale, picked off the actor when
    /// there are thousands to look at.
    private func localizedMemoryItems() async -> [AnySearchable<Schema.Kind>] {
        let items = memoryItems
        guard items.count >= 2_000 else { return items.filter(Self.isLocalized) }
        return await withTaskGroup(of: [AnySearchable<Schema.Kind>].self, returning: [AnySearchable<Schema.Kind>].self) { group in
            group.addTask(priority: .utility) { items.filter(Self.isLocalized) }
            return await group.next() ?? []
        }
    }

    // MARK: Rebuild

    private func acquireRebuildLock() async {
        if rebuildLock.tryAcquire() { return }
        await withCheckedContinuation { continuation in
            rebuildLock.enqueue(continuation)
        }
    }

    /// What a rebuild has to look at again.
    enum RebuildScope: Sendable {
        /// Every item and every row.
        case everything
        /// Only what can differ under another locale: items that carry localizations, and the
        /// rows of every table (their localized keys resolve per language). The projection of
        /// any other item is the same in every locale, so it is neither projected nor tokenized
        /// again, and the result is the index a full rebuild would produce.
        case localeChange
    }

    /// Re-reads the sources under the languages requested last and swaps the result in. The
    /// target is read once the lock is held, so a `refresh()` or an initial load queued behind a
    /// locale change rebuilds for that locale, not for the one it was called under. Queries keep
    /// using the previous generation until the swap.
    func rebuild(adoptingPersistedIndex: Bool = false, scope: RebuildScope = .everything) async {
        await acquireRebuildLock()
        defer { rebuildLock.release() }
        let target = requestedLanguages
        // A locale change whose request a later one superseded (back to what is in service) has
        // nothing left to do.
        if scope == .localeChange, target == languages { return }
        await rebuildLocked(languages: target, adoptingPersistedIndex: adoptingPersistedIndex, scope: scope)
    }

    private func rebuildLocked(languages target: ResolvedLanguages, adoptingPersistedIndex: Bool = false, scope: RebuildScope = .everything) async {
        defer { markReady() }

        if !ownsSources {
            // A service over a host-loaded index: the host's documents cannot be projected again
            // and are never replaced; the memory items indexed through the service are. The
            // languages change only when something was projected under them.
            if memoryItems.isEmpty {
                reporter.report(.rebuildSkipped(reason: "the service holds no items; index them again under the new locale"))
                return
            }
            sourceRevision &+= 1
            let revision = sourceRevision
            let memory = await project(memoryItems, languages: target)
            guard revision == sourceRevision else { return }
            await acquireMutationGate()
            defer { mutationGate.release() }
            if case .indexed(let index) = storage {
                await index.mutate(upserting: memory.documents, removing: [], metadata: Self.indexMetadata(languages: target, semantic: semantic, fingerprint: ""))
            }
            languages = target
            await upsertVectors(memory.embeddings)
            return
        }
        if memoryItems.isEmpty && databaseSources.isEmpty {
            reporter.report(.rebuildSkipped(reason: "the service holds no items"))
            languages = target
            return
        }

        sourceRevision &+= 1
        let revision = sourceRevision

        if adoptingPersistedIndex {
            // The persisted index answers queries from here on; the sources are still read below,
            // and what differs from the index is upserted or removed (section 9.2, rule 4). A
            // persisted index is a starting point, never a substitute for the rows.
            _ = await adoptPersistedIndex(languages: target)
        }

        // The narrow scope needs an index to patch and the previous rows of every table.
        var narrow = false
        if scope == .localeChange, case .indexed = storage {
            let tableCount = databaseSources.reduce(0) { $0 + $1.tables.count }
            narrow = tables.count == tableCount && tables.allSatisfy(\.isKnown)
        }

        // From the snapshot of the memory items to the swap, mutations are applied to the live
        // storage and journaled; they are replayed onto what is read here before the swap.
        rebuildJournal = []
        defer { rebuildJournal = nil }
        let memory = await project(narrow ? await localizedMemoryItems() : memoryItems, languages: target)
        guard revision == sourceRevision else { return }
        var documents = memory.documents
        var states: [TableState] = []
        var removals: [SearchableID] = []
        var readFailed = false
        for (sourceIndex, source) in databaseSources.enumerated() {
            for (tableIndex, table) in source.tables.enumerated() {
                var state = TableState(source: sourceIndex, table: tableIndex)
                do {
                    let rows = try await readWholeTable(table, key: TableKey(source: sourceIndex, table: tableIndex), on: source.connection, languages: target)
                    guard revision == sourceRevision else { return }
                    for row in rows {
                        state.ids.insert(row.document.id)
                        if let rowID = row.rowID { state.rows[rowID] = row.document.id }
                        documents.append(row.document)
                    }
                    state.isKnown = true
                    if narrow, let previous = tables.first(where: { $0.source == sourceIndex && $0.table == tableIndex }) {
                        removals.append(contentsOf: previous.ids.subtracting(state.ids))
                    }
                } catch is CancellationError {
                    return
                } catch {
                    reporter.report(.databaseFailure(table: table.name, message: String(describing: error)))
                    readFailed = true
                    if let previous = tables.first(where: { $0.source == sourceIndex && $0.table == tableIndex }), previous.isKnown {
                        // The rows could not be read: what was indexed for the table stays. The
                        // narrow path keeps it by not touching it; the full path carries the
                        // table's documents over from the live storage.
                        state = previous
                        if !narrow {
                            documents.append(contentsOf: await liveDocuments(of: previous.ids))
                        }
                    }
                }
                states.append(state)
            }
        }

        // Uniqueness of ids across sources is the host's responsibility; a clash is reported.
        // Within the memory items the projection has already seen to it.
        if !databaseSources.isEmpty {
            var seen = Set<SearchableID>()
            seen.reserveCapacity(documents.count)
            for document in documents where !seen.insert(document.id).inserted {
                reporter.report(.duplicateID(id: document.id))
            }
        }

        // The swap. The gate keeps every mutation out between the replay and the install, and
        // the journal is closed under it, so a mutation is either replayed here or applied to
        // the installed result, never lost in between.
        await acquireMutationGate()
        defer { mutationGate.release() }
        var embeddings = memory.embeddings
        let journal = rebuildJournal ?? []
        rebuildJournal = nil
        if !journal.isEmpty {
            await replay(journal, onto: &documents, removals: &removals, embeddings: &embeddings, languages: target)
        }

        // The ids the sources no longer hold lose their vectors with their documents.
        var vanished = removals
        if !narrow {
            let kept = Set(documents.map(\.id))
            for previous in tables { vanished.append(contentsOf: previous.ids.filter { !kept.contains($0) }) }
        }
        if narrow, case .indexed(let index) = storage {
            let metadata = Self.indexMetadata(languages: target, semantic: semantic, fingerprint: await contentFingerprint())
            guard revision == sourceRevision else { return }
            await index.mutate(upserting: documents, removing: removals, metadata: metadata)
        } else {
            scanEmbeddings = embeddings
            await install(documents, languages: target)
        }
        guard revision == sourceRevision else { return }
        tables = states
        languages = target
        if !vanished.isEmpty { await semantic?.remove(vanished) }
        await upsertVectors(memory.embeddings)
        // An index that stands in for rows that could not be read is not what the sources hold:
        // it is not persisted (the previous generation stays on disk), and the next read will.
        if !readFailed { await persistIndex() }
    }

    /// The stored documents of `ids`, from whichever storage serves the context.
    private func liveDocuments(of ids: Set<SearchableID>) async -> [SearchDocument] {
        guard !ids.isEmpty else { return [] }
        switch storage {
        case .indexed(let index):
            return await index.allDocuments().filter { ids.contains($0.id) }
        case .scan(let engine):
            return engine.documents.filter { ids.contains($0.id) }
        }
    }

    /// Applies the mutations that landed while a rebuild read its sources to the document set
    /// it read, in order: the last state of each id wins, journaled items are projected under
    /// the rebuild's languages, and the embeddings follow the documents.
    private func replay(
        _ journal: [JournalEntry],
        onto documents: inout [SearchDocument],
        removals: inout [SearchableID],
        embeddings: inout [SearchableID: [Float]],
        languages target: ResolvedLanguages
    ) async {
        var upserts: [SearchableID: AnySearchable<Schema.Kind>] = [:]
        var order: [SearchableID] = []
        var removed = Set<SearchableID>()
        func upsert(_ items: [AnySearchable<Schema.Kind>]) {
            for item in items {
                let id = item.searchID
                removed.remove(id)
                if upserts.updateValue(item, forKey: id) == nil { order.append(id) }
            }
        }
        func remove(_ ids: [SearchableID]) {
            for id in ids {
                upserts[id] = nil
                removed.insert(id)
            }
        }
        for entry in journal {
            switch entry {
            case .upsert(let items):
                upsert(items)
            case .remove(let ids):
                remove(ids)
            case .replace(let items, let dropped):
                remove(dropped)
                upsert(items)
            }
        }
        let touched = removed.union(upserts.keys)
        documents.removeAll { touched.contains($0.id) }
        removals.removeAll { upserts[$0] != nil }
        removals.append(contentsOf: removed)
        for id in removed { embeddings[id] = nil }
        let items = order.compactMap { upserts[$0] }
        guard !items.isEmpty else { return }
        let projection = await project(items, languages: target)
        documents.append(contentsOf: projection.documents)
        embeddings.merge(projection.embeddings) { _, new in new }
    }

    private func markReady() {
        isReady = true
        let waiters = readyWaiters
        readyWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    // MARK: Database rows

    struct ReadRow: Sendable {
        let document: SearchDocument
        let rowID: Int64?
    }

    /// Reads a table source in pages and projects every row through the item projector.
    func read(
        _ table: SearchTableSource<Schema>,
        on connection: any SearchDatabaseConnection,
        languages: ResolvedLanguages,
        rowIDs: [Int64]?
    ) async throws -> [ReadRow] {
        let rowProjector = SearchRowProjector<Schema>(source: table, languages: languages, resolver: localizedStrings, reporter: reporter)
        let reporter = reporter
        if localizedStrings == nil, table.fields.contains(where: \.isKeyed) {
            // Section 9.2: `localizedStrings` is required when any field is a localized key.
            reporter.report(.missingLocalizedStringResolver(table: table.name))
        }
        var result: [ReadRow] = []
        try await SearchRowReader.forEachPage(of: table, on: connection, pageSize: configuration.databasePageSize, rowIDs: rowIDs) { rows, layout in
            var session = SearchRowProjector<Schema>.Session()
            var items: [AnySearchable<Schema.Kind>] = []
            var identities: [SearchableID: Int64] = [:]
            items.reserveCapacity(rows.count)
            for row in rows {
                guard let projected = rowProjector.project(row, layout: layout, session: &session) else { continue }
                items.append(projected.item)
                if let rowID = projected.rowID { identities[projected.item.searchID] = rowID }
            }
            for document in Self.project(items, languages: languages, reporter: reporter).documents {
                result.append(ReadRow(document: document, rowID: identities[document.id]))
            }
        }
        return result
    }

    /// Reads a whole table. Pages are separate read transactions (section 9.2, rule 2), so a
    /// commit between two of them can move a row across a page boundary. When the change stream
    /// reports a commit on the table while it is being read, the table is read again; after a
    /// few attempts on a table that never rests, the last read stands, the changes that arrived
    /// during it are applied afterwards, and the condition is reported.
    func readWholeTable(
        _ table: SearchTableSource<Schema>,
        key: TableKey,
        on connection: any SearchDatabaseConnection,
        languages: ResolvedLanguages
    ) async throws -> [ReadRow] {
        readsInFlight[key, default: 0] += 1
        defer {
            readsInFlight[key, default: 1] -= 1
            if readsInFlight[key] == 0 {
                readsInFlight[key] = nil
                deferredChanges[key] = nil
            }
        }
        var attempt = 0
        while true {
            attempt += 1
            let serial = changeSerials[key, default: 0]
            deferredChanges[key] = []
            let rows = try await read(table, on: connection, languages: languages, rowIDs: nil)
            if changeSerials[key, default: 0] == serial { return rows }
            if attempt >= 3 {
                reporter.report(.sourceChangedWhileReading(table: table.name))
                for change in deferredChanges[key] ?? [] {
                    pendingChanges.append(PendingChange(source: key.source, change: change))
                }
                // Rows an OFFSET shift skipped are on no page of this read: the table is read once
                // more, whole, behind the changes already queued, when it rests.
                pendingChanges.append(PendingChange(source: key.source, change: SearchDatabaseChange(table: table.name, rowIDs: nil)))
                startChangeProcessor()
                return rows
            }
        }
    }

    // MARK: Change stream

    /// Subscribes to the boundary's change stream of every database source. The host wires
    /// update and commit hooks; the stream may stay silent.
    func startChangeObservers() {
        for (sourceIndex, source) in databaseSources.enumerated() {
            let stream = source.connection.changes(in: Set(source.tables.map(\.name)))
            maintenanceTasks.append(Task { [weak self] in
                for await change in stream {
                    guard let self else { return }
                    await self.receive(change, source: sourceIndex)
                }
            })
        }
    }

    /// Notes a change the moment it arrives, so a read in flight learns about it, and queues it.
    /// Changes are applied one at a time, in order, never while the sources are being re-read.
    func receive(_ change: SearchDatabaseChange, source sourceIndex: Int) {
        changesReceived &+= 1
        var isCoveredByAReadInFlight = true
        var matched = false
        for (tableIndex, table) in databaseSources[sourceIndex].tables.enumerated() where table.name == change.table {
            matched = true
            let key = TableKey(source: sourceIndex, table: tableIndex)
            changeSerials[key, default: 0] &+= 1
            if readsInFlight[key, default: 0] > 0 {
                // The reader sees the new serial and reads the table again, which covers it.
                deferredChanges[key, default: []].append(change)
            } else {
                isCoveredByAReadInFlight = false
            }
        }
        guard matched, !isCoveredByAReadInFlight else { return }
        // Commits that queue up on the same table are applied as one, wherever that table's entry
        // sits in the queue: each apply reads the rows as they are now, so the order across
        // tables does not matter.
        if let queued = pendingChanges.firstIndex(where: { $0.source == sourceIndex && $0.change.table == change.table }) {
            let merged: Set<Int64>?
            if let earlier = pendingChanges[queued].change.rowIDs, let later = change.rowIDs {
                merged = earlier.union(later)
            } else {
                merged = nil
            }
            pendingChanges[queued].change = SearchDatabaseChange(table: change.table, rowIDs: merged)
        } else {
            pendingChanges.append(PendingChange(source: sourceIndex, change: change))
        }
        startChangeProcessor()
    }

    private func startChangeProcessor() {
        guard changeProcessor == nil, !pendingChanges.isEmpty else { return }
        changeProcessor = Task { [weak self] in
            await self?.drainChanges()
        }
    }

    private func drainChanges() async {
        while !pendingChanges.isEmpty, !Task.isCancelled {
            let next = pendingChanges.removeFirst()
            await apply(next.change, source: next.source)
        }
        changeProcessor = nil
    }

    /// Applies one commit's changes to one table: changed rowids are re-read and upserted or
    /// removed; a change without rowids refreshes its table.
    func apply(_ change: SearchDatabaseChange, source sourceIndex: Int) async {
        // A rebuild re-reads every row; a change applied in the middle of one would be
        // overwritten by what the rebuild read before the commit.
        await acquireRebuildLock()
        defer { rebuildLock.release() }
        let revision = sourceRevision
        let source = databaseSources[sourceIndex]
        for (tableIndex, table) in source.tables.enumerated() where table.name == change.table {
            guard let known = tables.first(where: { $0.source == sourceIndex && $0.table == tableIndex }), known.isKnown else {
                // The index was adopted from storage and this table's rows were never read here.
                await rebuildLocked(languages: requestedLanguages)
                return
            }
            do {
                let incremental = change.rowIDs != nil && table.rowID != nil
                let rows: [ReadRow]
                if incremental {
                    rows = try await read(table, on: source.connection, languages: languages, rowIDs: change.rowIDs?.sorted())
                } else {
                    rows = try await readWholeTable(table, key: TableKey(source: sourceIndex, table: tableIndex), on: source.connection, languages: languages)
                }
                // Generation guard: a wholesale rebuild since the batch was read supersedes it.
                guard revision == sourceRevision,
                      let position = tables.firstIndex(where: { $0.source == sourceIndex && $0.table == tableIndex }) else { return }

                var state = incremental ? tables[position] : TableState(source: sourceIndex, table: tableIndex, isKnown: true)
                var removals: [SearchableID] = []
                var returned = Set<Int64>()
                for row in rows {
                    if let rowID = row.rowID {
                        returned.insert(rowID)
                        if incremental, let previous = state.rows[rowID], previous != row.document.id {
                            removals.append(previous)
                            state.ids.remove(previous)
                        }
                        state.rows[rowID] = row.document.id
                    }
                    state.ids.insert(row.document.id)
                }
                if incremental, let changed = change.rowIDs {
                    // A changed rowid that no longer comes back was deleted or left the predicate.
                    for rowID in changed where !returned.contains(rowID) {
                        if let previous = state.rows.removeValue(forKey: rowID) {
                            removals.append(previous)
                        }
                    }
                    // An id still mapped by another row (it moved rows in this commit) stays known.
                    state.ids = Set(state.rows.values)
                } else {
                    removals.append(contentsOf: tables[position].ids.subtracting(state.ids))
                }
                tables[position] = state
                // An id that moved to another row is upserted, not removed.
                let upserted = Set(rows.map(\.document.id))
                removals.removeAll { upserted.contains($0) }
                // Uniqueness across sources is the host's responsibility (section 9.2 rule 4): a row
                // that claims a memory item's id, or an id another table holds, is reported.
                for id in upserted where memoryPositions[id] != nil || tables.contains(where: { ($0.source != sourceIndex || $0.table != tableIndex) && $0.ids.contains(id) }) {
                    reporter.report(.duplicateID(id: id))
                }
                // A removed row that shadowed a memory item gives the item back its place.
                var documents = rows.map(\.document)
                let revived = removals.filter { memoryPositions[$0] != nil }
                if !revived.isEmpty {
                    removals.removeAll { memoryPositions[$0] != nil }
                    let items = revived.compactMap { memoryPositions[$0].map { memoryItems[$0] } }
                    documents += await project(items, languages: languages).documents
                }
                readRetries[TableKey(source: sourceIndex, table: tableIndex)] = nil
                await acquireMutationGate()
                await mutateDocuments(upserting: documents, removing: removals)
                await rebalanceStrategy()
                mutationGate.release()
                // Rows carry no vectors: a changed row's vector describes its old text and goes,
                // so the host's next embedMissing pass embeds the row again.
                if !removals.isEmpty || !upserted.isEmpty { await semantic?.remove(removals + Array(upserted)) }
            } catch is CancellationError {
                return
            } catch {
                reporter.report(.databaseFailure(table: table.name, message: String(describing: error)))
                // The rows stay stale otherwise: the table is read again, whole, once the source
                // may be readable again, a few times at most.
                let key = TableKey(source: sourceIndex, table: tableIndex)
                let attempts = readRetries[key, default: 0]
                if attempts < 3 {
                    readRetries[key] = attempts + 1
                    maintenanceTasks.append(Task { [weak self] in
                        try? await Task.sleep(nanoseconds: 200_000_000 << UInt64(attempts))
                        await self?.receive(SearchDatabaseChange(table: table.name, rowIDs: nil), source: sourceIndex)
                    })
                }
            }
        }
        schedulePersist()
    }

    // MARK: Persistence

    /// Persists shortly after the last change, so a burst of changes writes once. An index that
    /// is not persisted is folded back into one segment instead, once the burst is over.
    /// Test hook: the debounce and the deadline, in seconds.
    func setPersistTiming(debounce: TimeInterval, deadline: TimeInterval) {
        persistDebounce = debounce
        persistDeadline = deadline
        compactionDelay = debounce
    }

    func schedulePersist() {
        var index: LexicalIndex?
        if case .indexed(let current) = storage { index = current }
        let persists: Bool
        switch indexStorage {
        case .inMemory: persists = false
        // A service over a host-owned index never persists it; every context with an index does.
        case .files, .database: persists = ownsSources && index != nil
        }
        let now = DispatchTime.now()
        if let first = firstUnpersistedChange, persists,
           Double(now.uptimeNanoseconds - first.uptimeNanoseconds) / 1e9 >= persistDeadline {
            // Past the deadline: the pending persist is left to fire, so a steady stream of
            // changes cannot postpone persistence past the deadline plus one debounce.
            return
        }
        if firstUnpersistedChange == nil { firstUnpersistedChange = now }
        persistTask?.cancel()
        let debounce = persists ? persistDebounce : compactionDelay
        let released = ReleasedPersist(index: index, storage: indexStorage, contextID: contextID, connection: databaseSources.first?.connection, semantic: semantic, reporter: reporter)
        persistTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: SearchService.nanoseconds(debounce))
            } catch {
                return
            }
            if let self {
                if !persists, let index, await index.segmentCount > LexicalIndex.comfortableSegments, !Task.isCancelled, await !index.hasMappedBase {
                    // A base segment mapped from a file stays as it is: folding it would turn clean
                    // file-backed pages into a resident copy.
                    await index.compact()
                }
                await self.persistIndex()
            } else if persists {
                // The service was released inside the debounce: the changes it applied are written
                // anyway, from what the task holds (section 9.2 rule 6: the index commits with the
                // data).
                await released.write()
            }
        }
    }

    /// What a pending persist needs once the service is gone.
    struct ReleasedPersist: Sendable {
        let index: LexicalIndex?
        let storage: SearchIndexStorage
        let contextID: SearchContextID
        let connection: (any SearchDatabaseConnection)?
        let semantic: (any SemanticSearching)?
        let reporter: DiagnosticReporter

        func write() async {
            do {
                switch storage {
                case .inMemory:
                    break
                case .files(let directory):
                    if let index { try await index.save(to: SearchService.indexFileURL(in: directory, contextID: contextID)) }
                case .database(let prefix):
                    if let index, let connection, let segment = await index.compactedSegment() {
                        try await DatabaseIndexStore(prefix: prefix).save(segment, on: connection)
                    }
                }
            } catch {
                reporter.report(.persistenceFailed(message: String(describing: error)))
            }
            await semantic?.persist()
        }
    }

    func persistIndex() async {
        firstUnpersistedChange = nil
        if case .indexed(let index) = storage {
            do {
                switch indexStorage {
                case .inMemory:
                    break
                case .files(let directory):
                    if ownsSources {
                        // The file carries the identity of the items as they are now, so the next
                        // launch adopts it after incremental changes too.
                        await index.setMetadata(Self.indexMetadata(languages: languages, semantic: semantic, fingerprint: await contentFingerprint()))
                        try await index.save(to: Self.indexFileURL(in: directory, contextID: contextID))
                    }
                case .database(let prefix):
                    // Nothing is written when the tables already hold this state of the index.
                    if let connection = databaseSources.first?.connection {
                        let revision = await index.revision
                        if revision != databasePersistedRevision, let segment = await index.compactedSegment() {
                            try await DatabaseIndexStore(prefix: prefix).save(segment, on: connection)
                            databasePersistedRevision = revision
                        }
                    }
                }
            } catch {
                reporter.report(.persistenceFailed(message: String(describing: error)))
            }
        }
        // The vectors go with the documents, whatever the strategy: a removal that reached the
        // semantic channel at runtime is on disk before the next launch.
        await semantic?.persist()
    }

    /// Starts from the index a previous run persisted, when it was written for the same
    /// languages and model, so queries are answered at once; the caller then reads every source
    /// and reconciles the index with what the sources hold now.
    private func adoptPersistedIndex(languages target: ResolvedLanguages) async -> Bool {
        guard strategy != .scan else { return false }
        // Written by this context, for these sources, under these languages and this model.
        let expected = Self.indexMetadata(languages: target, semantic: semantic, fingerprint: sourcesIdentity)
        let index = LexicalIndex()
        do {
            switch indexStorage {
            case .inMemory:
                return false
            case .files(let directory):
                let url = Self.indexFileURL(in: directory, contextID: contextID)
                guard await FileIO.exists(url) else { return false }
                try await index.load(from: url, expecting: expected)
            case .database(let prefix):
                guard let connection = databaseSources.first?.connection,
                      let data = try await DatabaseIndexStore(prefix: prefix).load(on: connection) else { return false }
                try await index.adopt(data, expecting: expected)
            }
        } catch {
            reporter.report(.indexDiscarded(reason: String(describing: error)))
            return false
        }
        // A persisted index only stands in for an indexed context.
        let adoptedCount = await index.count
        guard strategy == .indexed || adoptedCount > configuration.scanThreshold else { return false }
        if case .database = indexStorage { databasePersistedRevision = await index.revision }
        Self.reportUnknownFilterRecords(await index.storedFilterRecords(), reporter: reporter)
        storage = .indexed(index)
        languages = target
        tables = databaseSources.enumerated().flatMap { sourceIndex, source in
            source.tables.indices.map { TableState(source: sourceIndex, table: $0) }
        }
        return true
    }
}

/// A stable 64-bit digest of what the projection reads from an item. FNV-1a over the UTF-8
/// bytes, every field introduced by a tag byte and its length so that fields cannot run into
/// one another, finished with a 64-bit mixer. Never `Hasher`, which is seeded per process.
enum ContentDigest {
    private static let offset: UInt64 = 0xcbf2_9ce4_8422_2325
    private static let prime: UInt64 = 0x0000_0100_0000_01B3

    @inline(__always)
    private static func mix(_ hash: inout UInt64, _ byte: UInt8) {
        hash ^= UInt64(byte)
        hash = hash &* prime
    }

    @inline(__always)
    private static func mix(_ hash: inout UInt64, _ value: UInt64) {
        var value = value
        for _ in 0..<8 {
            mix(&hash, UInt8(truncatingIfNeeded: value))
            value >>= 8
        }
    }

    private static func add(_ hash: inout UInt64, tag: UInt8, _ string: String) {
        mix(&hash, tag)
        var copy = string
        copy.withUTF8 { bytes in
            mix(&hash, UInt64(bytes.count))
            for byte in bytes { mix(&hash, byte) }
        }
    }

    private static func add(_ hash: inout UInt64, tag: UInt8, _ strings: [String]) {
        mix(&hash, tag)
        mix(&hash, UInt64(strings.count))
        for string in strings { add(&hash, tag: tag, string) }
    }

    /// SplitMix64's finalizer: spreads the FNV state over all 64 bits.
    static func finalize(_ value: UInt64) -> UInt64 {
        var z = value
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// The order-independent combination of every item's digest: a sum and an xor of re-mixed
    /// values, the same whichever order the items or their slices are visited in.
    struct Combined: Sendable {
        var sum: UInt64 = 0
        var mixed: UInt64 = 0

        mutating func add(_ hash: UInt64) {
            sum = sum &+ hash
            mixed ^= ContentDigest.finalize(hash ^ 0x9E37_79B9_7F4A_7C15)
        }

        mutating func add(_ other: Combined) {
            sum = sum &+ other.sum
            mixed ^= other.mixed
        }
    }

    /// Items per slice when the digest runs in parallel.
    static let sliceSize = 8_192

    /// `<quick>|<digest>`, the identity a persisted file carries.
    static func compound(quick: String, digest: String) -> String {
        quick + "|" + digest
    }

    /// The quick part of a stored identity; the whole string when it has no digest part.
    static func quickPart(of fingerprint: String) -> String {
        String(fingerprint.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
    }

    /// The digest part of a stored identity; `nil` for a file written without one, which is then
    /// not adopted.
    static func digestPart(of fingerprint: String) -> String? {
        let parts = fingerprint.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        return parts.count == 2 ? String(parts[1]) : nil
    }

    /// The quick fingerprint: count, ids, kinds, UTF-8 lengths of text and title, and dates.
    /// Cheap enough for `init(context:)`; blind to every edit that keeps them, which the digest
    /// catches in the background.
    static func quickFingerprint<Kind: SearchItemKind>(of items: [AnySearchable<Kind>]) -> String {
        var combined = Combined()
        for item in items {
            var hash = offset
            mix(&hash, fnv1a(item.searchID.rawValue))
            mix(&hash, fnv1a(item.searchKind.rawValue))
            mix(&hash, UInt64(item.searchText.utf8.count))
            if let title = (item.base as? any TitledSearchable)?.searchTitle { mix(&hash, UInt64(title.utf8.count)) }
            if let date = (item.base as? any TemporalSearchable)?.updatedAt { mix(&hash, date.timeIntervalSinceReferenceDate.bitPattern) }
            combined.add(finalize(hash))
        }
        return String(items.count, radix: 16) + "-" + describe(combined)
    }

    /// The full digest, computed in parallel slices off the caller's actor as child tasks of a
    /// task group; a slice stops at a cancellation check, and a digest computed under cancellation
    /// never matches a stored one.
    static func digest<Kind: SearchItemKind>(of items: [AnySearchable<Kind>]) async -> String {
        describe(await combined(items))
    }

    /// The full digest on the calling thread, for small sets and tests.
    static func digestSequentially<Kind: SearchItemKind>(of items: [AnySearchable<Kind>]) -> String {
        describe(combined(items, 0..<items.count))
    }

    /// Quick fingerprint and digest, both off the caller's actor.
    static func fingerprint<Kind: SearchItemKind>(of items: [AnySearchable<Kind>]) async -> String {
        await withTaskGroup(of: (Int, String).self, returning: String.self) { group in
            group.addTask(priority: .utility) { (0, quickFingerprint(of: items)) }
            group.addTask(priority: .utility) { (1, await digest(of: items)) }
            var parts = ["", ""]
            for await (index, part) in group { parts[index] = part }
            return compound(quick: parts[0], digest: parts[1])
        }
    }

    private static func describe(_ combined: Combined) -> String {
        String(combined.sum, radix: 16) + "-" + String(combined.mixed, radix: 16)
    }

    private static func combined<Kind: SearchItemKind>(_ items: [AnySearchable<Kind>]) async -> Combined {
        let count = items.count
        return await withTaskGroup(of: Combined.self, returning: Combined.self) { group in
            var start = 0
            repeat {
                let slice = start..<min(count, start + sliceSize)
                group.addTask(priority: .utility) { combined(items, slice) }
                start = slice.upperBound
            } while start < count
            var total = Combined()
            for await partial in group { total.add(partial) }
            return total
        }
    }

    /// One slice, checking for cancellation every 1,024 items (section 11, rule 4).
    private static func combined<Kind: SearchItemKind>(_ items: [AnySearchable<Kind>], _ range: Range<Int>) -> Combined {
        var combined = Combined()
        for (visited, index) in range.enumerated() {
            if visited % 1_024 == 1_023, Task.isCancelled { return combined }
            combined.add(digest(of: items[index]))
        }
        return combined
    }

    static func digest<Kind: SearchItemKind>(of item: AnySearchable<Kind>) -> UInt64 {
        var hash = offset
        let base = item.base
        add(&hash, tag: 1, item.searchID.rawValue)
        add(&hash, tag: 2, item.searchKind.rawValue)
        add(&hash, tag: 3, base.searchText)
        if let titled = base as? any TitledSearchable { add(&hash, tag: 4, titled.searchTitle) }
        if let keyworded = base as? any KeywordSearchable { add(&hash, tag: 5, keyworded.searchKeywords) }
        if let captioned = base as? any CaptionedSearchable {
            if let caption = captioned.searchCaption { add(&hash, tag: 6, caption) }
            if let text = captioned.searchOCRText { add(&hash, tag: 7, text) }
        }
        if let localized = base as? any LocalizedSearchable {
            if let language = localized.searchLanguage { add(&hash, tag: 8, language) }
            let localizations = localized.searchLocalizations
            mix(&hash, UInt8(9))
            mix(&hash, UInt64(localizations.count))
            for tag in localizations.keys.sorted() {
                guard let localization = localizations[tag] else { continue }
                add(&hash, tag: 10, tag)
                if let title = localization.title { add(&hash, tag: 11, title) }
                if let text = localization.text { add(&hash, tag: 12, text) }
                add(&hash, tag: 13, localization.keywords)
                if let caption = localization.caption { add(&hash, tag: 14, caption) }
            }
        }
        if let filterable = base as? any FilterableSearchable {
            let records = filterRecords(of: filterable)
            mix(&hash, UInt8(15))
            mix(&hash, UInt64(records.count))
            for record in records {
                add(&hash, tag: 16, record.key)
                add(&hash, tag: 17, record.value)
            }
        }
        if let temporal = base as? any TemporalSearchable {
            mix(&hash, UInt8(18))
            mix(&hash, temporal.updatedAt.timeIntervalSinceReferenceDate.bitPattern)
        }
        return finalize(hash)
    }

    /// The item's filter records in a fixed order (a set has none).
    private static func filterRecords(of item: any FilterableSearchable) -> [FilterRecord] {
        func open<Item: FilterableSearchable>(_ item: Item) -> [FilterRecord] {
            var records = item.searchFilters.map { FilterRecord(key: $0.key, value: $0.value) }
            records.sort { lhs, rhs in lhs.key == rhs.key ? lhs.value < rhs.value : lhs.key < rhs.key }
            return records
        }
        return open(item)
    }
}
