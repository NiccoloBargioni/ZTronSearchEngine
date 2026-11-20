import Foundation

/// BCP 47 helpers and the localization fallback chain of specification section 5.
enum LanguageTag {
    /// The BCP 47 tag of a locale: `it_IT` becomes `it-IT`, keywords are dropped.
    static func tag(for locale: Locale) -> String {
        canonical(locale.identifier)
    }

    /// Canonical BCP 47 spelling of a tag or locale identifier.
    static func canonical(_ identifier: String) -> String {
        var trimmed = identifier
        if let at = trimmed.firstIndex(of: "@") {
            trimmed = String(trimmed[..<at])
        }
        let canonical = Locale.canonicalLanguageIdentifier(from: trimmed)
        return canonical.isEmpty ? trimmed.replacingOccurrences(of: "_", with: "-") : canonical
    }

    /// The primary language subtag, lowercased: `it` for `it-IT`.
    static func language(of tag: String) -> String {
        let end = tag.firstIndex(where: { $0 == "-" || $0 == "_" }) ?? tag.endIndex
        return tag[..<end].lowercased()
    }

    /// The localizations to try for `preference`, best first: the exact tag, then the language
    /// matches Apple's rules pick. The base surface follows the chain and is not part of it.
    ///
    /// `Bundle.preferredLocalizations(from:forPreferences:)` does the matching so fallbacks
    /// follow Apple's rules: regions cross (`pt-BR` serves `pt-PT`), scripts do not (`zh-Hans`
    /// and bare `zh` never serve `zh-Hant-TW`, `sr-Latn` never serves `sr-Cyrl`). When nothing
    /// matches, the matcher answers with the development language, English, if it is on offer,
    /// and with an arbitrary entry otherwise; so English is put on offer whenever it is not the
    /// wanted language, and an answer counts only when it is one of the available tags and of
    /// the wanted language.
    static func chain(available: [String], preference: String) -> [String] {
        guard !available.isEmpty else { return [] }
        let wanted = canonical(preference)
        let wantedLanguage = language(of: wanted)
        let developmentLanguage = "en"
        var chain: [String] = []

        if let exact = available.first(where: { canonical($0).caseInsensitiveCompare(wanted) == .orderedSame }) {
            chain.append(exact)
        }
        let offer = wantedLanguage == developmentLanguage ? available : available + [developmentLanguage]
        for match in Bundle.preferredLocalizations(from: offer, forPreferences: [wanted])
        where available.contains(match) && language(of: canonical(match)) == wantedLanguage && !chain.contains(match) {
            chain.append(match)
        }
        // The bare language entry is a fallback when Apple's rules accept it for this preference
        // (they prefer a regional variant to it, and they refuse it across scripts).
        if let bare = available.first(where: { canonical($0).lowercased() == wantedLanguage }), !chain.contains(bare) {
            let probe = wantedLanguage == developmentLanguage ? [bare] : [bare, developmentLanguage]
            if Bundle.preferredLocalizations(from: probe, forPreferences: [wanted]).first == bare {
                chain.append(bare)
            }
        }
        return chain
    }

    /// `true` when two tags name the same language, whatever their region or script.
    static func sameLanguage(_ lhs: String, _ rhs: String) -> Bool {
        language(of: canonical(lhs)) == language(of: canonical(rhs))
    }
}

/// The languages one index generation is built for. Resolved once per generation.
public struct ResolvedLanguages: Sendable, Hashable {
    /// BCP 47 tag of the active locale.
    public let active: String
    /// BCP 47 tags whose surfaces feed `localizedAlt`, in preference order, without `active`.
    public let secondary: [String]
    /// `true` when every language an item is localized in feeds `localizedAlt`.
    public let includesAllLanguages: Bool

    public init(active: String, secondary: [String] = [], includesAllLanguages: Bool = false) {
        self.active = LanguageTag.canonical(active)
        // Every other preferred tag is a secondary language, the script and regional variants of
        // the active language included (`zh-Hant` next to `zh-Hans`, `pt-BR` next to `pt-PT`):
        // their surfaces differ, and a query typed in them must still hit (section 5, rule 3).
        // Only the active tag itself and repeats are dropped.
        var seen: Set<String> = [self.active.lowercased()]
        var unique: [String] = []
        for tag in secondary {
            let canonical = LanguageTag.canonical(tag)
            if seen.insert(canonical.lowercased()).inserted {
                unique.append(canonical)
            }
        }
        self.secondary = unique
        self.includesAllLanguages = includesAllLanguages
    }

    /// Resolves the policy of a configuration for a locale.
    public init(locale: Locale, configuration: SearchEngineConfiguration) {
        let active = LanguageTag.tag(for: locale)
        switch configuration.secondaryLanguages {
        case .preferredLanguages:
            self.init(active: active, secondary: configuration.preferredLanguages())
        case .explicit(let tags):
            self.init(active: active, secondary: tags)
        case .all:
            self.init(active: active, secondary: configuration.preferredLanguages(), includesAllLanguages: true)
        case .none:
            self.init(active: active)
        }
    }
}
