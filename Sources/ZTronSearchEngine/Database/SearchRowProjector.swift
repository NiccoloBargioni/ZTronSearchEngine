import Foundation

/// A database row as a searchable item.
///
/// Every row becomes a `SearchDocument` through the same projector as a memory item
/// (specification section 9.2, rule 3): the row is first turned into this item, with its base
/// surfaces and its per-language localizations, and then projected like any other. That is what
/// makes a database row rank identically to the same item held in memory.
struct SearchRowItem<Schema: SearchSchema>: Searchable, TitledSearchable, KeywordSearchable, CaptionedSearchable,
    LocalizedSearchable, FilterableSearchable, FieldLanguageSearchable {
    typealias Kind = Schema.Kind
    typealias Filter = Schema.Filter

    var searchID: SearchableID
    var searchKind: Schema.Kind
    var searchText: String = ""
    var searchTitle: String = ""
    var searchKeywords: [String] = []
    var searchCaption: String?
    var searchOCRText: String?
    var searchLanguage: String?
    var searchLocalizations: [String: SearchLocalization] = [:]
    var searchFilters: Set<Schema.Filter> = []
    var searchFieldLanguages = SearchFieldLanguages()
}

/// An item whose base surfaces carry one language tag each: a row whose literal fields keep the
/// tags the host declared (section 9.2, rule 3), next to keys resolved in another language.
/// Memory items speak one language per base surface set (`searchLanguage`); the projector reads
/// this when it is there.
protocol FieldLanguageSearchable: Searchable {
    /// Tags of `title`, `text`, `keywords`, `caption` and `ocrText`; `nil` = unknown. The
    /// `localizedAlt` entries are not used.
    var searchFieldLanguages: SearchFieldLanguages { get }
}

/// A row that carries `updatedAt`: the same item with `TemporalSearchable` semantics.
struct SearchDatedRowItem<Schema: SearchSchema>: Searchable, TitledSearchable, KeywordSearchable, CaptionedSearchable,
    LocalizedSearchable, FilterableSearchable, TemporalSearchable, FieldLanguageSearchable {
    typealias Kind = Schema.Kind
    typealias Filter = Schema.Filter

    var row: SearchRowItem<Schema>
    var updatedAt: Date
    var createdAt: Date { updatedAt }

    var searchID: SearchableID { row.searchID }
    var searchKind: Schema.Kind { row.searchKind }
    var searchText: String { row.searchText }
    var searchTitle: String { row.searchTitle }
    var searchKeywords: [String] { row.searchKeywords }
    var searchCaption: String? { row.searchCaption }
    var searchOCRText: String? { row.searchOCRText }
    var searchLanguage: String? { row.searchLanguage }
    var searchLocalizations: [String: SearchLocalization] { row.searchLocalizations }
    var searchFilters: Set<Schema.Filter> { row.searchFilters }
    var searchFieldLanguages: SearchFieldLanguages { row.searchFieldLanguages }
}

/// Turns rows into items (section 9.2, rule 3).
struct SearchRowProjector<Schema: SearchSchema>: Sendable {
    let source: SearchTableSource<Schema>
    let languages: ResolvedLanguages
    let resolver: (any LocalizedStringResolving)?
    let reporter: DiagnosticReporter

    struct ProjectedRow {
        let item: AnySearchable<Schema.Kind>
        let rowID: Int64?
    }

    /// Caches what does not depend on the row: the languages a catalog offers, the ones among
    /// them the projection reads, and the date formatters of the pass.
    struct Session {
        var catalogs: [CatalogKey: Catalog] = [:]
        var dates = SearchDateParser()

        struct CatalogKey: Hashable {
            let bundle: SearchBundleID
            let table: String?
        }

        /// What one strings catalog offers and what is worth resolving in it.
        struct Catalog {
            /// Catalog order: the first language is the base language.
            let available: [String]
            /// The languages the projection reads, in catalog order: the base language, the
            /// active language's fallback chain, the secondary languages' chains, and every
            /// language under `.all`. Keys are resolved in these only (the projector discards
            /// every other surface).
            let needed: [String]
        }
    }

    /// One part of a multi-valued surface (`text` joins its parts with newlines, `keywords`
    /// splits them): a literal, or a key with its string per language.
    private struct Part {
        var literal: String?
        var literalLanguage: String?
        /// Per canonical tag; the base string is the entry of `baseTag`.
        var strings: [String: String] = [:]
        var baseTag: String?
    }

    func project(_ row: SearchRow, layout: SearchRowLayout, session: inout Session) -> ProjectedRow? {
        guard layout.id < row.values.count, let rawID = row.values[layout.id]?.stringValue, !rawID.isEmpty else { return nil }
        let id: SearchableID
        switch source.identity {
        case .tablePrefixed: id = SearchableID(source.name + "#" + rawID)
        case .verbatim: id = SearchableID(rawID)
        case .prefixed(let prefix): id = SearchableID(prefix + rawID)
        }
        var item = SearchRowItem<Schema>(searchID: id, searchKind: source.kind)
        // Every field, in declaration order, with its value per language.
        var parts: [(role: SearchField, separator: String?, part: Part)] = []

        for (index, field) in source.fields.enumerated() where index < layout.fields.count {
            let columns = layout.fields[index]
            guard columns.value < row.values.count, let value = row.values[columns.value]?.stringValue,
                  SearchProjector.nonEmpty(value) != nil else { continue }

            var catalog: (table: String?, bundle: SearchBundleID)?
            var literalLanguage: String?
            switch field.encoding {
            case .literal(let language):
                literalLanguage = language
            case .localizedKey(let table, let bundle):
                catalog = (table, bundle)
            case .perRow(_, let table, let bundle):
                if let flag = columns.isKey, flag < row.values.count, row.values[flag]?.isTruthy == true {
                    catalog = (table, bundle)
                }
            }

            guard let catalog else {
                // A literal: the value is the text, in the language the host declared.
                parts.append((role: field.role, separator: field.separator, part: Part(literal: value, literalLanguage: literalLanguage.map(LanguageTag.canonical))))
                continue
            }

            // A localization key: resolved per language the projection reads. The raw key never
            // enters the index.
            guard let resolver else {
                // Reported once per table by the reader; here the field just indexes nothing.
                continue
            }
            let needed = self.catalog(catalog, resolver: resolver, session: &session).needed
            var part = Part()
            for language in needed {
                guard let string = resolver.string(forKey: value, table: catalog.table, bundle: catalog.bundle, language: language),
                      SearchProjector.nonEmpty(string) != nil else { continue }
                let tag = LanguageTag.canonical(language)
                // The catalog lists its base language first. Its string is the base surface every
                // other language falls back to, exactly like the base surface of a memory item;
                // when the base language has no string for the key, the first language that has
                // one stands in.
                if part.baseTag == nil { part.baseTag = tag }
                part.strings[tag] = string
            }
            if part.baseTag == nil {
                reporter.debug(.unresolvedLocalizationKey(key: value, table: catalog.table, language: languages.active))
                continue
            }
            parts.append((role: field.role, separator: field.separator, part: part))
        }

        // The base surface of each role is its parts in field order, each in its base language;
        // a localization holds the same parts with every key in that language, so a literal is
        // never shadowed by a language switch. The base language's strings are the base surface
        // itself, never a localization of it.
        var tags = Set<String>()
        for (_, _, part) in parts {
            for tag in part.strings.keys where tag != part.baseTag { tags.insert(tag) }
        }
        for role in [SearchField.title, .text, .keywords, .caption, .ocrText] {
            let fields = parts.filter { $0.role == role }
            guard !fields.isEmpty else { continue }
            let base: [(separator: String?, value: String)] = fields.map {
                (separator: $0.separator, value: $0.part.literal ?? $0.part.strings[$0.part.baseTag ?? ""] ?? "")
            }
            assign(base, to: role, in: &item)
            // Literal fields keep their declared tag; a key is in its base language. One tag for
            // the surface when every part agrees, else unknown.
            let partLanguages = Set(fields.map { $0.part.literal != nil ? $0.part.literalLanguage : $0.part.baseTag })
            item.searchFieldLanguages[role] = partLanguages.count == 1 ? partLanguages.first ?? nil : nil
            guard role != .ocrText else { continue }   // Recognized text is never localized.
            for tag in tags {
                // A role whose keys have nothing in this language has no localized surface.
                guard fields.contains(where: { $0.part.strings[tag] != nil }) else { continue }
                let localized: [(separator: String?, value: String)] = fields.map { field in
                    let part = field.part
                    return (separator: field.separator, value: part.literal ?? part.strings[tag] ?? part.strings[part.baseTag ?? ""] ?? "")
                }
                var localization = item.searchLocalizations[tag] ?? SearchLocalization()
                switch role {
                case .title: localization.title = Self.joined(localized)
                case .text: localization.text = Self.joined(localized)
                case .keywords: localization.keywords = Self.keywords(localized)
                case .caption: localization.caption = Self.joined(localized)
                case .ocrText, .localizedAlt: break
                }
                item.searchLocalizations[tag] = localization
            }
        }
        // The document's language: the one every base surface agrees on.
        let surfaceLanguages = Set(parts.map { $0.part.literal != nil ? $0.part.literalLanguage : $0.part.baseTag })
        if surfaceLanguages.count == 1, let language = surfaceLanguages.first ?? nil {
            item.searchLanguage = language
        }

        for (index, column) in source.filters.enumerated() where index < layout.filters.count {
            guard layout.filters[index] < row.values.count, let value = row.values[layout.filters[index]]?.stringValue else { continue }
            for part in Self.split(value, separator: column.separator) {
                if let filter = Schema.Filter(key: column.key, value: part) {
                    item.searchFilters.insert(filter)
                } else {
                    reporter.report(.unknownFilter(id: id, record: FilterRecord(key: column.key, value: part)))
                }
            }
        }

        let rowID = layout.rowID.flatMap { $0 < row.values.count ? row.values[$0]?.integerValue : nil }
        if let column = layout.updatedAt, column < row.values.count, let date = row.values[column]?.dateValue(using: &session.dates) {
            return ProjectedRow(item: AnySearchable(SearchDatedRowItem(row: item, updatedAt: date)), rowID: rowID)
        }
        return ProjectedRow(item: AnySearchable(item), rowID: rowID)
    }

    /// What a strings catalog offers and which of its languages this projection reads: the base
    /// language, the active language's fallback chain, the secondary languages' chains, and
    /// every language under `.all`. Computed once per catalog and pass.
    private func catalog(
        _ catalog: (table: String?, bundle: SearchBundleID), resolver: any LocalizedStringResolving, session: inout Session
    ) -> Session.Catalog {
        let key = Session.CatalogKey(bundle: catalog.bundle, table: catalog.table)
        if let cached = session.catalogs[key] { return cached }
        let available = resolver.languages(bundle: catalog.bundle, table: catalog.table)
        var wanted = Set<String>()
        if let base = available.first { wanted.insert(base) }
        for preference in [languages.active] + languages.secondary {
            wanted.formUnion(LanguageTag.chain(available: available, preference: preference))
        }
        let needed = languages.includesAllLanguages ? available : available.filter { wanted.contains($0) }
        let entry = Session.Catalog(available: available, needed: needed)
        session.catalogs[key] = entry
        return entry
    }

    /// Puts the base value of a role in place: the parts in field order.
    private func assign(_ parts: [(separator: String?, value: String)], to role: SearchField, in item: inout SearchRowItem<Schema>) {
        switch role {
        case .title: item.searchTitle = Self.joined(parts)
        case .text: item.searchText = Self.joined(parts)
        case .keywords: item.searchKeywords = Self.keywords(parts)
        case .caption: item.searchCaption = Self.joined(parts)
        case .ocrText: item.searchOCRText = Self.joined(parts)
        case .localizedAlt: break
        }
    }

    /// Single-valued and text surfaces: the parts joined by newlines.
    private static func joined(_ parts: [(separator: String?, value: String)]) -> String {
        parts.map(\.value).filter { SearchProjector.nonEmpty($0) != nil }.joined(separator: "\n")
    }

    /// The keywords surface: every part split by its own separator.
    private static func keywords(_ parts: [(separator: String?, value: String)]) -> [String] {
        parts.flatMap { split($0.value, separator: $0.separator) }.filter { SearchProjector.nonEmpty($0) != nil }
    }

    static func split(_ value: String, separator: String?) -> [String] {
        guard let separator, !separator.isEmpty else { return [value] }
        return value.components(separatedBy: separator)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
