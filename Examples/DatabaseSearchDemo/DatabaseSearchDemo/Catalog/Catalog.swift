import Foundation
import ZTronSearchEngine
import ZTronSearchEngineSQLite

/// The four tables of the ZTron dump the demo searches.
///
/// Each table is one `SearchTableSource`, and every row of a source has the source's kind, so
/// here a kind *is* a table: restricting the kinds of a query restricts the tables it searches.
enum CatalogTable: String, SearchItemKind, CaseIterable, Identifiable {
    case game = "GAME"
    case map = "MAP"
    case tool = "TOOL"
    case visualMedia = "VISUAL_MEDIA"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .game: "Games"
        case .map: "Maps"
        case .tool: "Tools"
        case .visualMedia: "Visual media"
        }
    }

    var systemImage: String {
        switch self {
        case .game: "gamecontroller"
        case .map: "map"
        case .tool: "wrench.and.screwdriver"
        case .visualMedia: "photo.on.rectangle"
        }
    }
}

/// The schema of the demo's one search context. Tables are told apart by kind, so the demo needs
/// no filter type of its own and takes the engine's string filter.
enum CatalogSchema: SearchSchema {
    typealias Kind = CatalogTable
    typealias Filter = ZTronStringFilter
}

// MARK: - Columns

/// How the value stored in a column is read.
enum KeyTreatment: Sendable, Hashable {
    /// Always read as a key of the catalog. Nearly every value is a dotted key ending in
    /// `.tool.name`, `.caption`, `.searchLabel` or `.search.label`, or the dotted name of a
    /// visual media row. In the sample, the names of two tools take other forms, TOOL#36's
    /// `skull locations` and TOOL#96's `wwii.tfr.side.quests.classic.ppsh`, in their rows and in
    /// the tool column of their visual media. The engine indexes the key's strings, never the
    /// key: a key the catalog lacks indexes nothing.
    case key
    /// A key when the catalog translates it, the text itself otherwise: what
    /// `String(localized:)` makes of a value. Game, studio, map and tab names are stored this
    /// way: as plain names, nearly all of which the catalog does not translate, and one tab,
    /// `bo3.de.wonder.weapons`, as a key. ZombieTron never looks these values up; the demo reads
    /// them as keys because it reads every field as one, and the untranslated ones stay
    /// searchable as written.
    ///
    /// The gallery of a visual media row, shown for context only, is read this way too, as
    /// ZombieTron shows it: as its string when the catalog translates it. Its values are another
    /// kind, nearly all dotted keys (64 of the sample's 69), 43 of them translated.
    case keyOrText
}

/// A column of a table, and the part it plays in the search.
struct CatalogColumn: Sendable, Hashable, Identifiable {
    let name: String
    /// The field the value feeds. `nil`: context the detail view shows, not indexed.
    let role: SearchField?
    let treatment: KeyTreatment

    var id: String { name }

    init(_ name: String, _ role: SearchField?, _ treatment: KeyTreatment) {
        self.name = name
        self.role = role
        self.treatment = treatment
    }
}

extension CatalogTable {
    /// The columns the demo reads, in the order the detail view lists them: the indexed ones,
    /// and the text columns that place a row in the dump. The rest (positions, file types and
    /// extensions, asset names, `isSolver`) are left out.
    var columns: [CatalogColumn] {
        switch self {
        case .game:
            [CatalogColumn("name", .title, .keyOrText),
             CatalogColumn("studio", .keywords, .keyOrText)]
        case .map:
            [CatalogColumn("name", .title, .keyOrText),
             CatalogColumn("game", .keywords, .keyOrText)]
        case .tool:
            [CatalogColumn("name", .title, .key),
             CatalogColumn("tab", .keywords, .keyOrText),
             CatalogColumn("map", .text, .keyOrText),
             CatalogColumn("game", .text, .keyOrText)]
        case .visualMedia:
            [CatalogColumn("name", .title, .key),
             CatalogColumn("description", .caption, .key),
             CatalogColumn("searchLabel", .keywords, .key),
             // ZombieTron shows a result's gallery when the catalog translates it (110 rows of
             // the sample).
             CatalogColumn("gallery", nil, .keyOrText),
             CatalogColumn("tab", nil, .keyOrText),
             CatalogColumn("tool", nil, .key),
             CatalogColumn("map", nil, .keyOrText),
             CatalogColumn("game", nil, .keyOrText)]
        }
    }
}

// MARK: - Strings

/// ZombieTron's string catalog, as the build bundles it: the sample of its `Localizable.xcstrings`
/// in SampleData, unless the build is pointed at another catalog, compiled into the `ZombieTron`
/// strings table of every language it has (`en`, `it`).
///
/// The engine resolves keys through ``resolver``; the views read the same strings through
/// ``display(_:language:)``.
struct CatalogStrings: Sendable {
    /// The strings table the catalog is compiled into.
    static let table = "ZombieTron"

    let resolver: BundleLocalizedStringResolver
    /// The languages of the table, the development language first.
    let languages: [String]

    init(bundle: Bundle = .main) {
        resolver = BundleLocalizedStringResolver(bundles: [.main: bundle])
        languages = resolver.languages(bundle: .main, table: Self.table)
    }

    /// The string of `key` in `language`; `nil` when that language has none.
    func string(forKey key: String, language: String) -> String? {
        resolver.string(forKey: key, table: Self.table, bundle: .main, language: language)
    }

    /// `true` when a language of the catalog has a string for `value` other than `value` itself.
    ///
    /// ZombieTron's `String.isTranslated()` asks only the language the app runs in. Asking every
    /// language keeps the index the same whatever that language is; on the key-or-text values
    /// of the dump the two agree.
    func isTranslated(_ value: String) -> Bool {
        languages.contains { language in
            guard let string = string(forKey: value, language: language) else { return false }
            return string != value
        }
    }

    /// What `String(localized:)` shows for a stored value: its string in `language`, else in
    /// the development language, else the value itself.
    func display(_ value: String, language: String) -> String {
        if let string = string(forKey: value, language: language) { return string }
        if let base = languages.first, let string = string(forKey: value, language: base) { return string }
        return value
    }

    /// The language of the catalog that a BCP 47 tag asks for (`it-IT` → `it`); the development
    /// language when the catalog does not have it.
    func language(matching tag: String) -> String {
        if languages.contains(tag) { return tag }
        let code = Locale(identifier: tag).language.languageCode?.identifier
            ?? String(tag.prefix { $0 != "-" && $0 != "_" })
        return languages.first { Locale(identifier: $0).language.languageCode?.identifier == code }
            ?? languages.first
            ?? tag
    }
}
