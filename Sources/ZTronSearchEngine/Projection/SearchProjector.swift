import Foundation

/// Lets the projector reach the item inside an ``AnySearchable`` without knowing its kind.
protocol ErasedSearchable {
    var erasedBase: any Searchable { get }
}

extension AnySearchable: ErasedSearchable {
    var erasedBase: any Searchable { base }
}

/// Builds the engine-side read model of an item (specification section 6).
///
/// Projection is a pure function: the same item and languages always yield the same document.
/// Optional capabilities are detected by conformance here, at projection time.
public struct SearchProjector: Sendable {
    public let languages: ResolvedLanguages

    public init(languages: ResolvedLanguages) {
        self.languages = languages
    }

    /// Projects one item for a locale. `secondaryLanguages` are the BCP 47 tags whose surfaces
    /// feed `localizedAlt`; the engine passes the user's other preferred languages.
    public static func project(_ item: any Searchable, locale: Locale, secondaryLanguages: [String] = []) -> SearchDocument {
        let projector = SearchProjector(languages: ResolvedLanguages(active: LanguageTag.tag(for: locale), secondary: secondaryLanguages))
        return projector.project(item)
    }

    public func project(_ item: any Searchable) -> SearchDocument {
        var session = Session()
        return project(item, session: &session).document
    }

    // MARK: Batch projection

    /// Caches the fallback chains, which depend only on the set of localizations an item has;
    /// items of one catalog nearly always share that set.
    struct Session {
        var chains: [ChainKey: [String]] = [:]

        struct ChainKey: Hashable {
            let available: [String]
            let preference: String
        }

        mutating func chain(available: [String], preference: String) -> [String] {
            let key = ChainKey(available: available, preference: preference)
            if let cached = chains[key] { return cached }
            let chain = LanguageTag.chain(available: available, preference: preference)
            chains[key] = chain
            return chain
        }
    }

    struct Projection {
        var document: SearchDocument
        /// The item's filter type when it is `FilterableSearchable`, for the schema check.
        var filterType: Any.Type?
        /// A precomputed vector the item carries.
        var embedding: [Float]?
    }

    func project(_ item: any Searchable, session: inout Session) -> Projection {
        let base = (item as? any ErasedSearchable)?.erasedBase ?? item
        let localized = base as? any LocalizedSearchable
        let baseLanguage = localized?.searchLanguage.map(LanguageTag.canonical)
        // A row carries one tag per base surface: literal fields keep the tag the host declared.
        let fieldLanguages = (base as? any FieldLanguageSearchable)?.searchFieldLanguages
        let localizations = localized?.searchLocalizations ?? [:]
        let available = localizations.keys.sorted()

        let baseTitle = Self.nonEmpty((base as? any TitledSearchable)?.searchTitle)
        let baseText = base.searchText
        let baseKeywords = ((base as? any KeywordSearchable)?.searchKeywords ?? []).filter { Self.nonEmpty($0) != nil }
        let captioned = base as? any CaptionedSearchable
        let baseCaption = Self.nonEmpty(captioned?.searchCaption)
        let ocrText = Self.nonEmpty(captioned?.searchOCRText)

        // Field resolution: exact tag, language match, base surface (section 5, rule 2).
        let activeChain = available.isEmpty ? [] : session.chain(available: available, preference: languages.active)

        var title = baseTitle
        var titleLanguage = fieldLanguages?.title ?? baseLanguage
        var text = baseText
        var textLanguage = fieldLanguages?.text ?? baseLanguage
        var keywords = baseKeywords
        var keywordsLanguage = fieldLanguages?.keywords ?? baseLanguage
        var caption = baseCaption
        var captionLanguage = fieldLanguages?.caption ?? baseLanguage
        let ocrLanguage = fieldLanguages?.ocrText ?? baseLanguage
        var winner: String?
        var alt: [String] = []
        var altLanguages: [String?] = []

        func appendAlt(_ value: String?, _ language: String?) {
            guard let value = Self.nonEmpty(value), !alt.contains(value) else { return }
            alt.append(value)
            altLanguages.append(language)
        }

        for tag in activeChain.reversed() {
            guard let localization = localizations[tag] else { continue }
            let canonical = LanguageTag.canonical(tag)
            if let value = Self.nonEmpty(localization.title) { title = value; titleLanguage = canonical; winner = canonical }
            if let value = Self.nonEmpty(localization.text) { text = value; textLanguage = canonical; winner = canonical }
            let localizedKeywords = localization.keywords.filter { Self.nonEmpty($0) != nil }
            if !localizedKeywords.isEmpty { keywords = localizedKeywords; keywordsLanguage = canonical; winner = canonical }
            if let value = Self.nonEmpty(localization.caption) { caption = value; captionLanguage = canonical; winner = canonical }
        }

        // A base surface shadowed by a localization is a surface in the base language. It feeds
        // `localizedAlt` when the policy covers that language: under `.all`, or when a second
        // installed language is the base language. Otherwise the base surface is only a fallback
        // (section 5): under `.none` nothing but the active locale's surfaces is indexed.
        func covers(_ language: String?) -> Bool {
            if languages.includesAllLanguages { return true }
            guard let language else { return false }
            return languages.secondary.contains { LanguageTag.sameLanguage($0, language) }
        }
        // Multi-valued surfaces stay one element per value, so a phrase never matches across
        // two keywords (`SearchDocument.forEachSurface`).
        if title != baseTitle, covers(fieldLanguages?.title ?? baseLanguage) { appendAlt(baseTitle, fieldLanguages?.title ?? baseLanguage) }
        if text != baseText, covers(fieldLanguages?.text ?? baseLanguage) { appendAlt(baseText, fieldLanguages?.text ?? baseLanguage) }
        if keywords != baseKeywords, covers(fieldLanguages?.keywords ?? baseLanguage) {
            for keyword in baseKeywords where !keywords.contains(keyword) { appendAlt(keyword, fieldLanguages?.keywords ?? baseLanguage) }
        }
        if caption != baseCaption, covers(fieldLanguages?.caption ?? baseLanguage) { appendAlt(baseCaption, fieldLanguages?.caption ?? baseLanguage) }

        // Secondary languages (section 5, rule 3): every surface of theirs that did not win a
        // primary field. A tag the active chain also holds still counts when its surface lost
        // (a `pt-BR` title next to the `pt-PT` one that won), so a query typed in it hits.
        if !available.isEmpty {
            var taken = Set<String>()
            var secondaryTags: [String] = []
            for preference in languages.secondary {
                for tag in session.chain(available: available, preference: preference) where taken.insert(tag).inserted {
                    secondaryTags.append(tag)
                }
            }
            if languages.includesAllLanguages {
                for tag in available where taken.insert(tag).inserted {
                    secondaryTags.append(tag)
                }
            }
            for tag in secondaryTags {
                guard let localization = localizations[tag] else { continue }
                let canonical = LanguageTag.canonical(tag)
                if let value = Self.nonEmpty(localization.title), value != title { appendAlt(value, canonical) }
                if let value = Self.nonEmpty(localization.text), value != text { appendAlt(value, canonical) }
                for keyword in localization.keywords where Self.nonEmpty(keyword) != nil && !keywords.contains(keyword) {
                    appendAlt(keyword, canonical)
                }
                if let value = Self.nonEmpty(localization.caption), value != caption { appendAlt(value, canonical) }
            }
        }

        var filters: [FilterRecord] = []
        var filterType: Any.Type?
        if let filterable = base as? any FilterableSearchable {
            (filters, filterType) = Self.records(of: filterable)
        }

        let document = SearchDocument(
            id: base.searchID,
            kind: Self.rawKind(of: item),
            language: winner ?? baseLanguage,
            title: title,
            text: text,
            keywords: keywords,
            caption: caption,
            ocrText: ocrText,
            localizedAlt: alt,
            filters: filters,
            updatedAt: (base as? any TemporalSearchable)?.updatedAt,
            languages: SearchFieldLanguages(
                title: titleLanguage,
                text: textLanguage,
                keywords: keywordsLanguage,
                caption: captionLanguage,
                ocrText: ocrLanguage,
                localizedAlt: altLanguages
            )
        )
        return Projection(
            document: document,
            filterType: filterType,
            embedding: (base as? any EmbeddableSearchable)?.embedding
        )
    }

    private static func rawKind(of item: any Searchable) -> String {
        func open<Item: Searchable>(_ item: Item) -> String { item.searchKind.rawValue }
        return open(item)
    }

    private static func records(of item: any FilterableSearchable) -> ([FilterRecord], Any.Type) {
        func open<Item: FilterableSearchable>(_ item: Item) -> ([FilterRecord], Any.Type) {
            var records: [FilterRecord] = []
            records.reserveCapacity(item.searchFilters.count)
            for filter in item.searchFilters {
                records.append(FilterRecord(key: filter.key, value: filter.value))
            }
            // A set has no order; the projection must be the same every time.
            records.sort { (lhs: FilterRecord, rhs: FilterRecord) -> Bool in
                if lhs.key == rhs.key { return lhs.value < rhs.value }
                return lhs.key < rhs.key
            }
            return (records, Item.Filter.self)
        }
        return open(item)
    }

    @inline(__always)
    static func nonEmpty(_ value: String?) -> String? {
        guard let value, value.contains(where: { !$0.isWhitespace }) else { return nil }
        return value
    }
}
