import Combine
import Foundation
import ZTronSearchEngine

/// The language the index reads its keys in first. Every language stays searchable; this one
/// feeds the main fields and the strings the results show.
enum SearchLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case english
    case italian

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "System"
        case .english: "English"
        case .italian: "Italiano"
        }
    }

    var locale: Locale {
        switch self {
        case .system: .current
        case .english: Locale(identifier: "en")
        case .italian: Locale(identifier: "it")
        }
    }

    /// The catalog language picked; `nil` for System, which resolves at launch or when picked.
    var code: String? {
        switch self {
        case .system: nil
        case .english: "en"
        case .italian: "it"
        }
    }

    /// The choice that picks the catalog language `code`: English for "en".
    init?(code: String) {
        guard let language = Self.allCases.first(where: { $0.code == code }) else { return nil }
        self = language
    }
}

/// The state of the screen: the dump being indexed, the text and table filter of the query, and
/// the hits of the last one.
@MainActor
final class SearchModel: ObservableObject {
    enum Status: Equatable {
        case loading
        case ready
        case reindexing
        case failed(String)
    }

    @Published private(set) var status: Status = .loading
    @Published var text = "" {
        didSet { if text != oldValue { search() } }
    }
    @Published var filter = TableFilter() {
        didSet { if filter != oldValue { search() } }
    }
    @Published private(set) var language: SearchLanguage = .system
    /// The catalog language the results are shown in; empty until the dump is indexed.
    @Published private(set) var displayLanguage = ""
    /// The catalog language a rebuild in progress indexes in; `nil` when none runs. The rows
    /// shown meanwhile still come from the old index, in ``displayLanguage``.
    @Published private(set) var pendingLanguage: String?
    @Published private(set) var results: [CatalogResult] = []
    @Published private(set) var isSearching = false
    @Published private(set) var hasMore = false
    @Published private(set) var rowCounts: [CatalogTable: Int] = [:]
    /// The catalog's strings; known before the dump is indexed, and kept if opening it fails.
    @Published private(set) var strings: CatalogStrings?

    private(set) var catalog: CatalogSearch?
    private var searchTask: Task<Void, Never>?
    private var pageTask: Task<Void, Never>?
    /// Bumped by every query; work started for an older one publishes nothing.
    @Published private(set) var revision: UInt64 = 0
    private var snapshotGeneration: UInt64 = 0
    private var nextCursor: SearchCursor?

    static let pageSize = 30

    /// `true` when the query has text to search for.
    var hasText: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Opens the dump bundled with the app and indexes it.
    func start() async {
        guard catalog == nil, status == .loading else { return }
        guard let dump = Bundle.main.url(forResource: "ztron_dump", withExtension: "sqlite3") else {
            status = .failed("ztron_dump.sqlite3 is not in the app bundle. The \"Bundle ZTron data\" build phase copies it; see the build log.")
            return
        }
        let strings = CatalogStrings()
        guard !strings.languages.isEmpty else {
            status = .failed("The \(CatalogStrings.table) strings table is not in the app bundle. The \"Bundle ZTron data\" build phase compiles it; see the build log.")
            return
        }
        self.strings = strings
        do {
            let catalog = try await CatalogSearch.open(dump: dump, strings: strings, locale: language.locale)
            self.catalog = catalog
            rowCounts = catalog.counts
            displayLanguage = await catalog.displayLanguage()
            status = .ready
            search()
        } catch {
            status = .failed("The dump could not be opened: \(error)")
        }
    }

    /// Rebuilds the index under `language` and searches again.
    ///
    /// The rows that answer the query stay, with their count and where the list is scrolled,
    /// until the rebuild ends. Rows still waiting for the answer to a newer query go at once,
    /// and so do the rows when a query or a filter changes meanwhile: the screen waits for the
    /// new index (see ``search(trigger:)``).
    ///
    /// One rebuild at a time: the language menu is disabled until the index is ready, and a pick
    /// that arrives meanwhile is ignored. (A second `setLocale` during a rebuild is compared with
    /// the languages still installed, so the model and the index could end up apart.)
    ///
    /// A pick that resolves to the catalog language already active, such as English after
    /// System on an English device, is recorded and rebuilds nothing: the index would read the
    /// same strings.
    func setLanguage(_ language: SearchLanguage) {
        guard language != self.language, status == .ready, let catalog else { return }
        let target = catalog.strings.language(matching: language.locale.identifier)
        self.language = language
        guard target != displayLanguage else { return }
        pendingLanguage = target
        pauseForRebuild()
        status = .reindexing
        Task { [weak self] in
            await catalog.service.setLocale(language.locale)
            let displayLanguage = await catalog.displayLanguage()
            guard let self else { return }
            // The rows shown come from the old index: they go with the old language, and the
            // text and filter, which may have changed meanwhile, are searched at once.
            self.results = []
            self.displayLanguage = displayLanguage
            self.pendingLanguage = nil
            self.status = .ready
            self.search(trigger: .submit)
        }
    }

    /// Searches for the text under the table filter, replacing the results as snapshots arrive.
    func search(trigger: SearchTrigger = .typing) {
        guard let catalog else { return }
        guard status == .ready else {
            // The rows of the old index don't answer a query made during a rebuild: the screen
            // waits for the rebuild, whose closing search runs the current text and filter.
            if status == .reindexing { awaitRebuild() }
            return
        }
        cancelSearch()
        let revision = revision
        let query = catalog.query(text, filter: filter, limit: Self.pageSize)
        isSearching = true
        searchTask = Task { [weak self] in
            for await snapshot in await catalog.service.results(for: query, trigger: trigger) {
                let results = await catalog.results(for: snapshot.hits)
                guard let self, !Task.isCancelled, revision == self.revision else { return }
                self.results = results
                if snapshot.isFinal {
                    self.snapshotGeneration = snapshot.generation
                    self.nextCursor = snapshot.nextCursor
                    self.hasMore = snapshot.nextCursor != nil
                    self.isSearching = false
                }
            }
            guard let self, revision == self.revision else { return }
            self.isSearching = false
        }
    }

    /// Appends the next page of the last query's hits.
    func loadNextPage() {
        guard let catalog, let cursor = nextCursor, pageTask == nil else { return }
        let revision = revision
        let generation = snapshotGeneration
        pageTask = Task { [weak self] in
            let page = try? await catalog.service.page(after: cursor, generation: generation)
            let more = await catalog.results(for: page?.hits ?? [])
            guard let self, !Task.isCancelled, revision == self.revision else { return }
            let shown = Set(self.results.map(\.id))
            self.results += more.filter { !shown.contains($0.id) }
            self.nextCursor = page?.nextCursor
            self.hasMore = page?.nextCursor != nil
            self.pageTask = nil
        }
    }

    /// Stops the last query's work for a rebuild. Once that query is answered, what it shows
    /// stays: its rows, whether more follow (the row that loads the next page, and the "+" of a
    /// query's count), and its revision, so the list stays where it was scrolled. Its cursor
    /// goes, since it points into the old index: the search that closes the rebuild starts the
    /// query over. While it is still being answered, the rows on screen answer an older query,
    /// so they go, as for a query made during the rebuild.
    private func pauseForRebuild() {
        guard !isSearching else {
            awaitRebuild()
            return
        }
        searchTask?.cancel()
        searchTask = nil
        pageTask?.cancel()
        pageTask = nil
        nextCursor = nil
    }

    /// Clears the rows on screen and waits for the rebuild, whose closing search answers the
    /// current text and filter.
    private func awaitRebuild() {
        cancelSearch()
        results = []
        isSearching = true
    }

    private func cancelSearch() {
        revision &+= 1
        searchTask?.cancel()
        searchTask = nil
        pageTask?.cancel()
        pageTask = nil
        nextCursor = nil
        hasMore = false
        isSearching = false
    }
}
