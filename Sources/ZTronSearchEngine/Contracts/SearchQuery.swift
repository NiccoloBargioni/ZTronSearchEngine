import Foundation

/// A structured part of a query that is not free text.
public enum SearchQueryToken<Schema: SearchSchema>: Sendable, Hashable {
    /// Hard constraint; a case of the host's filter enum.
    case filter(Schema.Filter)
    /// Restricts results to one class of item.
    case kind(Schema.Kind)
    /// Required exact phrase; never fuzzed, never prefix-matched.
    case phrase(String)
}

/// Opaque position in a final snapshot's retained list.
public struct SearchCursor: Sendable, Hashable, Codable {
    /// Offset of the next hit in the retained list.
    public let offset: Int

    public init(offset: Int) {
        self.offset = offset
    }
}

/// What to search for (specification section 9).
public struct SearchQuery<Schema: SearchSchema>: Sendable, Hashable {
    public var text: String
    /// `.filter(Schema.Filter)`, `.kind(Schema.Kind)`, `.phrase(String)`.
    public var tokens: [SearchQueryToken<Schema>]
    /// The hard constraints in force: the ones set here plus the one each `.filter` token
    /// carries. Setting it sets the explicit ones; a token's constraint goes with the token, so a
    /// chip removed later stops constraining.
    public var filters: Set<Schema.Filter> {
        get {
            var result = explicitFilters
            for case .filter(let filter) in tokens { result.insert(filter) }
            return result
        }
        set { explicitFilters = newValue.subtracting(tokenFilters) }
    }
    /// The kinds in force, `nil` = every kind: the ones set here plus the one each `.kind` token
    /// carries, with the same rule as ``filters``.
    public var kinds: Set<Schema.Kind>? {
        get {
            var result = explicitKinds
            for case .kind(let kind) in tokens { result = (result ?? []).union([kind]) }
            return result
        }
        set { explicitKinds = newValue.map { $0.subtracting(tokenKinds) } }
    }
    /// What the host set apart from the tokens; ``filters`` and ``kinds`` add the tokens on top.
    var explicitFilters: Set<Schema.Filter>
    var explicitKinds: Set<Schema.Kind>?
    /// `nil` = the engine's active locale.
    public var locale: Locale?
    public var limit: Int = 20
    public var cursor: SearchCursor?

    /// Token-to-query mapping is a pure function of the query as it is now: `.filter` tokens
    /// join ``filters``, `.kind` tokens join ``kinds``, `.phrase` becomes a required exact
    /// phrase, and a token removed later takes its constraint with it.
    public init(
        text: String,
        tokens: [SearchQueryToken<Schema>] = [],
        filters: Set<Schema.Filter> = [],
        kinds: Set<Schema.Kind>? = nil
    ) {
        self.text = text
        self.tokens = tokens
        self.explicitFilters = filters
        self.explicitKinds = kinds
    }
}

extension SearchQuery {
    /// The constraints the tokens carry.
    var tokenFilters: Set<Schema.Filter> {
        var result = Set<Schema.Filter>()
        for case .filter(let filter) in tokens { result.insert(filter) }
        return result
    }

    var tokenKinds: Set<Schema.Kind> {
        var result = Set<Schema.Kind>()
        for case .kind(let kind) in tokens { result.insert(kind) }
        return result
    }

    /// Filters in force: the same as ``filters``, kept for callers that spell it this way.
    public var resolvedFilters: Set<Schema.Filter> { filters }

    /// Kinds in force: the same as ``kinds``; `nil` = every kind.
    public var resolvedKinds: Set<Schema.Kind>? { kinds }

    /// Required exact phrases carried by `.phrase` tokens, in order.
    public var phrases: [String] {
        tokens.compactMap { token in
            if case .phrase(let phrase) = token { return phrase }
            return nil
        }
    }

    /// `true` when the query carries no free text, only tokens or filters.
    public var isTokensOnly: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// How a query reached the engine. It decides the throttling (specification section 10).
public enum SearchTrigger: Sendable, Hashable {
    /// A keystroke: lexical after the lexical debounce, semantic after the typing pause.
    case typing
    /// The search key: every phase runs immediately.
    case submit
}
