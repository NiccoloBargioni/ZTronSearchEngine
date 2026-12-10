import Foundation
import SQLite3
import Testing
import ZTronSearchEngine
import ZTronSearchEngineSQLite
@testable import DatabaseSearchDemo

// These tests run inside the app, which carries the dump and the compiled catalog: the "Bundle
// ZTron data" phase puts them there. They are written against the sample in SampleData, a tenth
// of the dump's tools and visual media with every row above them; the rows keep the dump's
// rowids, so an ID such as TOOL#62 names the same row in both.

/// Opens the bundled dump, and runs queries to their final snapshot.
enum Catalogs {
    static func open(locale: Locale) async throws -> CatalogSearch {
        let dump = try #require(
            Bundle.main.url(forResource: "ztron_dump", withExtension: "sqlite3"),
            "The Bundle ZTron data phase did not copy the dump into the app"
        )
        let strings = CatalogStrings()
        try #require(Set(strings.languages).isSuperset(of: ["en", "it"]), "The ZombieTron table lacks en or it")
        return try await CatalogSearch.open(dump: dump, strings: strings, locale: locale)
    }

    /// The hits of the final snapshot of `text` under `filter`.
    static func hits(
        _ text: String,
        _ filter: TableFilter = TableFilter(),
        limit: Int = 200,
        in catalog: CatalogSearch
    ) async throws -> [SearchHit<CatalogTable>] {
        var final: SearchSnapshot<CatalogSchema>?
        let query = catalog.query(text, filter: filter, limit: limit)
        for await snapshot in await catalog.service.results(for: query, trigger: .submit) where snapshot.isFinal {
            final = snapshot
        }
        return try #require(final, "No final snapshot for \"\(text)\"").hits
    }

    /// Every hit of `text` under `filter`, page after page, as the app scrolls through them.
    static func allHits(
        _ text: String,
        _ filter: TableFilter = TableFilter(),
        pageSize: Int = 500,
        in catalog: CatalogSearch
    ) async throws -> [SearchHit<CatalogTable>] {
        var final: SearchSnapshot<CatalogSchema>?
        let query = catalog.query(text, filter: filter, limit: pageSize)
        for await snapshot in await catalog.service.results(for: query, trigger: .submit) where snapshot.isFinal {
            final = snapshot
        }
        let first = try #require(final, "No final snapshot for \"\(text)\"")
        var hits = first.hits
        var cursor = first.nextCursor
        while let next = cursor {
            let page = try await catalog.service.page(after: next, generation: first.generation)
            hits += page.hits
            cursor = page.nextCursor
        }
        return hits
    }
}

/// The dump indexed once in English, for the tests that only read it.
private actor EnglishCatalog {
    static let shared = EnglishCatalog()
    private var opening: Task<CatalogSearch, any Error>?

    func catalog() async throws -> CatalogSearch {
        if let opening { return try await opening.value }
        let opening = Task { try await Catalogs.open(locale: Locale(identifier: "en")) }
        self.opening = opening
        return try await opening.value
    }
}

private func id(_ rawValue: String) -> SearchableID { SearchableID(rawValue) }

// The service runs one query at a time and a newer one cancels the one before, so the queries of
// these tests go one after the other.
@Suite("Searching the dump", .serialized)
struct CatalogSearchTests {
    // MARK: Table filter

    @Test func thePassthroughSearchesEveryTable() async throws {
        // Kino der Toten is two maps, the title of TOOL#201 (Kino der Toten Reel), the map of two
        // more tools (TOOL#124 and TOOL#226), and nine captions of visual media,
        // VISUAL_MEDIA#1787 among them.
        let catalog = try await EnglishCatalog.shared.catalog()
        let hits = try await Catalogs.allHits("kino der toten", in: catalog)
        let ids = Set(hits.map(\.id))
        #expect(ids.isSuperset(of: [
            id("MAP#33"), id("MAP#50"), id("TOOL#201"), id("TOOL#124"), id("TOOL#226"), id("VISUAL_MEDIA#1787"),
        ]))

        // No constraint lets through what a constraint on every table lets through.
        var everyTable = TableFilter()
        everyTable.includeAll()
        #expect(everyTable.kinds != nil)
        #expect(Set(try await Catalogs.allHits("kino der toten", everyTable, in: catalog).map(\.id)) == ids)
    }

    @Test func anExcludedTableHasNoHits() async throws {
        let catalog = try await EnglishCatalog.shared.catalog()
        var filter = TableFilter()
        filter.toggle(.map)
        let hits = try await Catalogs.hits("kino der toten", filter, in: catalog)
        #expect(hits.contains { $0.kind == .tool })
        #expect(!hits.contains { $0.kind == .map })
    }

    @Test func anIncludedTableIsTheOnlyOneSearched() async throws {
        // Maps, tools and visual media all match this query: only the visual media may come back.
        let catalog = try await EnglishCatalog.shared.catalog()
        var filter = TableFilter()
        filter.only(.visualMedia)
        let hits = try await Catalogs.allHits("kino der toten", filter, in: catalog)
        #expect(hits.contains { $0.id == id("VISUAL_MEDIA#1787") })
        #expect(hits.allSatisfy { $0.kind == .visualMedia })
        #expect(!hits.contains { [id("MAP#33"), id("MAP#50"), id("TOOL#201")].contains($0.id) })
    }

    @Test func everyTableExcludedMatchesNothing() async throws {
        let catalog = try await EnglishCatalog.shared.catalog()
        var filter = TableFilter()
        for table in CatalogTable.allCases {
            filter.toggle(table)
        }
        #expect(try await Catalogs.hits("kino der toten", filter, in: catalog).isEmpty)
        #expect(try await Catalogs.hits("", filter, in: catalog).isEmpty)
    }

    @Test func anEmptyQueryThroughThePassthroughMatchesNothing() async throws {
        let catalog = try await EnglishCatalog.shared.catalog()
        #expect(try await Catalogs.hits("", in: catalog).isEmpty)
    }

    @Test func anEmptyQueryThroughATableFilterListsTheTable() async throws {
        let catalog = try await EnglishCatalog.shared.catalog()
        var filter = TableFilter()
        filter.only(.game)
        let hits = try await Catalogs.hits("", filter, limit: 50, in: catalog)
        #expect(hits.count == 10)
        #expect(hits.count == catalog.counts[.game])
        #expect(hits.allSatisfy { $0.kind == .game })
        #expect(hits.allSatisfy { $0.matchedField == nil })

        // Text with no word to match is searched like an empty field.
        #expect(try await Catalogs.hits("-", filter, limit: 50, in: catalog).map(\.id) == hits.map(\.id))
        #expect(try await Catalogs.hits("-", in: catalog).isEmpty)
    }

    @Test func anEmptyQueryListsEveryRowOfTheIncludedTables() async throws {
        // The engine keeps 200 hits by default; the demo's limits reach every row of the dump.
        let catalog = try await EnglishCatalog.shared.catalog()
        var visualMedia = TableFilter()
        visualMedia.only(.visualMedia)
        let listed = try await Catalogs.allHits("", visualMedia, in: catalog)
        #expect(listed.count == catalog.counts[.visualMedia])
        #expect(Set(listed.map(\.id)).count == listed.count)
        #expect(listed.allSatisfy { $0.kind == .visualMedia })

        var everyTable = TableFilter()
        everyTable.includeAll()
        let all = try await Catalogs.allHits("", everyTable, in: catalog)
        #expect(all.count == catalog.counts.values.reduce(0, +))
        for table in CatalogTable.allCases {
            #expect(all.filter { $0.kind == table }.count == catalog.counts[table], "\(table.rawValue)")
        }
    }

    @Test func aOneLetterQueryIsSearchedThroughThePassthroughToo() async throws {
        // GAME#12 is "black ops 6". A query with a kind constraint is never too short for the
        // engine, so this only holds for the passthrough because the demo searches one letter.
        let catalog = try await EnglishCatalog.shared.catalog()
        let throughPassthrough = try await Catalogs.allHits("6", in: catalog)
        #expect(throughPassthrough.contains { $0.id == id("GAME#12") })
        var everyTable = TableFilter()
        everyTable.includeAll()
        let throughFilter = try await Catalogs.allHits("6", everyTable, in: catalog)
        #expect(Set(throughFilter.map(\.id)) == Set(throughPassthrough.map(\.id)))
    }

    @Test func aShortPrefixReachesEveryWordItStarts() async throws {
        // The last word of a query matches the words it starts: "s" completes 184 words, and
        // "sledgehammer", of the studio of GAME#4 to #6, is only the 64th most frequent: the
        // engine's default of 32 completions, chosen across every table, would find no game.
        let catalog = try await EnglishCatalog.shared.catalog()
        var games = TableFilter()
        games.only(.game)
        let s = Set(try await Catalogs.allHits("s", games, in: catalog).map(\.id))
        #expect(s.isSuperset(of: (4...6).map { id("GAME#\($0)") }))
        // Deeper still, "strings", in TOOL#11 (Puppet Strings) alone, is the 175th. TOOL#11 has
        // no other s-word, so it takes a limit of at least 175 completions.
        var tools = TableFilter()
        tools.only(.tool)
        #expect(try await Catalogs.allHits("s", tools, in: catalog).contains { $0.id == id("TOOL#11") })

        // Every map named with an m-word: die maschine, moon, citadelle des morts, mob of the
        // dead. The default would find the last alone.
        var maps = TableFilter()
        maps.only(.map)
        let m = Set(try await Catalogs.allHits("m", maps, in: catalog).map(\.id))
        #expect(m.isSuperset(of: [28, 32, 59, 62].map { id("MAP#\($0)") }))

        // An ordinary prefix as well, within the default: "treyarch", the studio of GAME#7 and of
        // GAME#9 to #13, is the 23rd of the 96 words "t" completes. "t" finds the games that have
        // a t-word, and no other.
        let t = Set(try await Catalogs.allHits("t", games, in: catalog).map(\.id))
        let tGames = try await Self.rows(of: [.game], in: catalog) { words in words.contains { $0.hasPrefix("t") } }
        #expect(tGames.contains(id("GAME#7")))
        #expect(t == tGames)
    }

    @Test func aCommonWordReachesEveryRowItMatches() async throws {
        // "the" is a word of more rows than the engine keeps by default, 200 hits and 200 entries
        // of each channel's ranking: under the defaults, some rows that have it would be left out.
        let catalog = try await EnglishCatalog.shared.catalog()
        let the = try await Self.rows(of: CatalogTable.allCases, in: catalog) { $0.contains("the") }
        try #require(the.count > SearchLimits.default.retainedHits, "\(the.count) rows")
        try #require(the.count > SearchLimits.default.fusionEntriesPerChannel, "\(the.count) rows")
        let foundThe = Set(try await Catalogs.allHits("the", in: catalog).map(\.id))
        #expect(the.isSubset(of: foundThe), "Missing: \(the.subtracting(foundThe).prefix(10))")

        // "stanza" is a word of 94 visual media rows: 92 through their Italian caption, and
        // VISUAL_MEDIA#1418 and #1446 through their Italian search label alone. Typo corrections
        // add 2.
        let hits = try await Catalogs.allHits("stanza", in: catalog)
        let found = Set(hits.map(\.id))
        #expect(found.count == hits.count)
        let expected = try await Self.rows(of: CatalogTable.allCases, in: catalog) { $0.contains("stanza") }
        #expect(expected.count == 94)
        #expect(expected.isSubset(of: found), "Missing: \(expected.subtracting(found).prefix(10))")
        #expect(hits.count == 96)
    }

    // MARK: Ranking

    @Test func anExactNameRanksFirst() async throws {
        // Under the engine's default length normalization MAP#62 ranks 7th, below captions that
        // mention it: see CatalogSearch.profile. Under either, the two maps named kino der toten
        // follow TOOL#201, Kino der Toten Reel.
        let catalog = try await EnglishCatalog.shared.catalog()
        for (query, expected) in [("black ops", "GAME#9"), ("der eisendrache", "MAP#54"), ("mob of the dead", "MAP#62")] {
            let first = try await Catalogs.hits(query, limit: 5, in: catalog).first
            #expect(first?.id == id(expected), "\(query)")
        }
        let kino = try await Catalogs.hits("kino der toten", limit: 3, in: catalog).map(\.id)
        #expect(Set(kino).isSuperset(of: [id("MAP#33"), id("MAP#50")]), "\(kino)")
    }

    // MARK: Fields as localization keys

    @Test func aKeyIsFoundThroughTheStringsOfEveryLanguage() async throws {
        let catalog = try await EnglishCatalog.shared.catalog()
        // The policy itself: on a simulator whose preferred language is Italian, the engine's
        // default (the preferred languages) indexes the same strings as `.all` would.
        #expect(await catalog.service.resolvedLanguages.includesAllLanguages)
        let english = try #require(try await Catalogs.hits("meat is murder", in: catalog).first { $0.id == id("TOOL#62") })
        #expect(english.matchedField == .title)
        #expect(english.matchedLanguage == "en")
        let italian = try #require(try await Catalogs.hits("carne infetta", in: catalog).first { $0.id == id("TOOL#62") })
        #expect(italian.matchedField == .localizedAlt)
        #expect(italian.matchedLanguage == "it")

        let document = try #require(await catalog.service.document(for: id("TOOL#62")))
        #expect(document.title == "Meat Is Murder")
        #expect(document.localizedAlt.contains { $0.contains("Carne Infetta") })
    }

    @Test func aSearchLabelKeyIsFoundInItalian() async throws {
        let catalog = try await EnglishCatalog.shared.catalog()
        let hit = try #require(try await Catalogs.hits("orsacchiotto", in: catalog).first { $0.id == id("VISUAL_MEDIA#257") })
        #expect(hit.matchedLanguage == "it")
    }

    @Test func aTranslatedNameIsReadAsAKey() async throws {
        // TOOL#118's tab, "side quests", is a key of the catalog: Side Quests, Sfide Secondarie.
        let catalog = try await EnglishCatalog.shared.catalog()
        let document = try #require(await catalog.service.document(for: id("TOOL#118")))
        #expect(document.keywords == ["Side Quests"])
        #expect(document.localizedAlt.contains("Sfide Secondarie"))
        // Only the Italian string has this word. ("sfide secondarie" would be credited to the
        // English keyword: "sfide" is a fuzzy match of "Side", in a field that weighs more.)
        let hit = try #require(try await Catalogs.hits("secondarie", in: catalog).first { $0.id == id("TOOL#118") })
        #expect(hit.matchedField == .localizedAlt)
        #expect(hit.matchedLanguage == "it")
    }

    @Test func anUntranslatedNameIsReadAsText() async throws {
        // Each key-or-text column that feeds a field, through a value the catalog does not
        // translate: read as a key, it would index nothing.
        let catalog = try await EnglishCatalog.shared.catalog()
        let game = try #require(await catalog.service.document(for: id("GAME#7")))
        #expect(game.title == "black ops cold war")
        #expect(game.keywords == ["treyarch"])
        let map = try #require(await catalog.service.document(for: id("MAP#33")))
        #expect(map.title == "kino der toten")
        #expect(map.keywords == ["black ops"])
        // TOOL#62's tab, map and game.
        let tool = try #require(await catalog.service.document(for: id("TOOL#62")))
        #expect(tool.keywords == ["easter egg"])
        #expect(tool.text == "infection\nadvanced warfare")
    }

    @Test func aKeyMissingFromTheCatalogIndexesNothing() async throws {
        // TOOL#36's name, "skull locations", is not a key of the catalog.
        let catalog = try await EnglishCatalog.shared.catalog()
        let document = try #require(await catalog.service.document(for: id("TOOL#36")))
        #expect((document.title ?? "").isEmpty)
        #expect(document.keywords == ["skullhop"])
    }

    @Test func noDocumentHoldsARawKey() async throws {
        // A key column always holds a key, and a key-or-text column holds one when the catalog
        // translates it. The index may hold what a key resolves to, never the key: no surface of
        // a document may be one of the keys stored in its row.
        //
        // The columns that hold nothing but keys, whatever CatalogTable says of them: read from
        // the code under test, a key column turned key-or-text would take its untranslated keys
        // (8 search labels) out of the check along with the index.
        let keyColumns: [CatalogTable: Set<String>] = [.tool: ["name"], .visualMedia: ["name", "description", "searchLabel"]]
        let catalog = try await EnglishCatalog.shared.catalog()
        let strings = catalog.strings
        var leaks: [String] = []
        var checked = 0
        for table in CatalogTable.allCases {
            let ids = try await Self.ids(of: table, in: catalog)
            try #require(!ids.isEmpty, "\(table.rawValue) has no rows")
            #expect(ids.count == catalog.counts[table], "\(table.rawValue)")
            let rows = try await catalog.rows(for: ids)
            #expect(rows.count == ids.count, "\(table.rawValue)")
            for documentID in ids {
                guard let row = rows[documentID], let document = await catalog.service.document(for: documentID) else { continue }
                let keys = table.columns.compactMap { column -> String? in
                    guard column.role != nil, let value = row.value(of: column.name), !value.isEmpty,
                          keyColumns[table, default: []].contains(column.name) || strings.isTranslated(value),
                          // A key whose string is the key itself is rightly indexed as that string.
                          !strings.languages.contains(where: { strings.string(forKey: value, language: $0) == value })
                    else { return nil }
                    return value
                }
                checked += keys.count
                if !Set(Self.surfaces(of: document)).isDisjoint(with: keys) {
                    leaks.append(documentID.rawValue)
                }
            }
        }
        // 35 tool names, 283 visual media names and as many captions, 58 search labels, and 14
        // translated tabs. The count reads the dump and the catalog, not the treatments: a key
        // column turned key-or-text shows in the leaks, and a key-or-text column turned key in
        // anUntranslatedNameIsReadAsText.
        #expect(checked == 673)
        #expect(leaks.isEmpty, "Raw keys indexed in \(leaks.prefix(10))")
    }

    /// The IDs of the rows of `table`, read from the dump. The sample keeps the rowids of the
    /// whole dump, so they skip the rows it leaves out.
    private static func ids(of table: CatalogTable, in catalog: CatalogSearch) async throws -> [SearchableID] {
        let statement = SearchSQL(template: "SELECT rowid FROM " + SearchSQL.quote(table.rawValue) + " ORDER BY rowid")
        let rowIDs = try await catalog.connection.read { reader in
            try reader.rows(statement).compactMap { row -> Int64? in
                guard case .int(let rowID)? = row.values.first ?? nil else { return nil }
                return rowID
            }
        }
        return rowIDs.map { id("\(table.rawValue)#\($0)") }
    }

    /// The rows of `tables` whose indexed document has words that satisfy `matches`, read from
    /// the documents themselves: every field, every language.
    private static func rows(
        of tables: [CatalogTable],
        in catalog: CatalogSearch,
        where matches: (Set<String>) -> Bool
    ) async throws -> Set<SearchableID> {
        var rows: Set<SearchableID> = []
        for table in tables {
            let ids = try await Self.ids(of: table, in: catalog)
            try #require(!ids.isEmpty, "\(table.rawValue) has no rows")
            for documentID in ids {
                guard let document = await catalog.service.document(for: documentID) else { continue }
                if matches(Self.surfaces(of: document).reduce(into: Set<String>()) { $0.formUnion(Self.words(of: $1)) }) {
                    rows.insert(documentID)
                }
            }
        }
        return rows
    }

    /// Every string a document holds, one value per element.
    private static func surfaces(of document: SearchDocument) -> [String] {
        [document.title, document.caption].compactMap { $0 }
            + document.keywords + document.localizedAlt
            + document.text.split(separator: "\n").map(String.init)
    }

    /// The words of `text`, lowercased.
    private static func words(of text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }

    // MARK: Presentation

    @Test func aRowIsHeadedByItsBestString() async throws {
        let catalog = try await EnglishCatalog.shared.catalog()
        let strings = catalog.strings

        // VISUAL_MEDIA#2205 resolves only its search label, which heads it.
        let nuke = try await Self.result("nuke kaboom", "VISUAL_MEDIA#2205", in: catalog)
        #expect(nuke.headline(strings: strings, language: "en") == "Nuke Kaboom")
        #expect(nuke.headlineField == .keywords)
        #expect(!nuke.headlineIsMissingKey(strings: strings))

        // TOOL#36's name key is missing from the catalog: the key heads the row, as a missing key.
        let skull = try await Self.result("skullhop", "TOOL#36", in: catalog)
        #expect(skull.headline(strings: strings, language: "en") == "skull locations")
        #expect(skull.headlineField == nil)
        #expect(skull.headlineIsMissingKey(strings: strings))

        // An untranslated map name is text, indexed as the title: not a missing key.
        let kino = try await Self.result("kino der toten", "MAP#33", in: catalog)
        #expect(kino.headline(strings: strings, language: "en") == "kino der toten")
        #expect(kino.headlineField == .title)
        #expect(!kino.headlineIsMissingKey(strings: strings))

        // Rows with two strings, headed by the better one. VISUAL_MEDIA#212 resolves a title
        // (a David Savage quote) and a caption; VISUAL_MEDIA#257 a caption and a search label.
        let quote = try await Self.result("david savage", "VISUAL_MEDIA#212", in: catalog)
        #expect(quote.headlineField == .title)
        #expect(quote.headline(strings: strings, language: "en") == quote.document?.title)
        let bear = try await Self.result("orsacchiotto", "VISUAL_MEDIA#257", in: catalog)
        #expect(bear.headlineField == .caption)
        #expect(bear.headline(strings: strings, language: "en") == bear.document?.caption?.trimmingCharacters(in: .whitespaces))

        // VISUAL_MEDIA#635's English caption ends with a line break, which would add an empty
        // line to the row: the headline leaves it out.
        let hut = try await Self.result("small hut", "VISUAL_MEDIA#635", in: catalog)
        let caption = try #require(hut.document?.caption)
        #expect(caption.hasSuffix("\n"))
        #expect(hut.headlineField == .caption)
        #expect(hut.headline(strings: strings, language: "en") == String(caption.dropLast()))
    }

    @Test func aSnippetStartsAtAWordNearItsMatch() async throws {
        // "lockdown" is only in the English caption of VISUAL_MEDIA#2525, 206 characters in:
        // past the three lines of a result row.
        let catalog = try await EnglishCatalog.shared.catalog()
        let result = try await Self.result("lockdown", "VISUAL_MEDIA#2525", in: catalog)
        #expect(result.hit.matchedField == .caption)
        let whole = String(try #require(result.matchedSnippet()).characters)
        #expect(whole.count > 200)
        func window(_ lead: Int) throws -> String { String(try #require(result.matchedSnippet(lead: lead)).characters) }
        // 32 characters back is the start of "Washing"; 35 is inside "the", and the window
        // moves on to the next word rather than back to that one, so as not to pass the lead.
        let ellipsis = MatchedLine.ellipsis
        #expect(try window(32) == ellipsis + "Washing Machine and surviving a Lockdown sequence.")
        #expect(try window(35) == ellipsis + "Washing Machine and surviving a Lockdown sequence.")
        #expect(try window(8) == ellipsis + "a Lockdown sequence.")
        #expect(try window(0) == ellipsis + "Lockdown sequence.")
        #expect(whole.hasSuffix(try window(32).dropFirst(ellipsis.count)))

        // "Turtle" is 34 characters into "Inside the building at the top of Turtle Island, …":
        // 32 back is inside "Inside", which the window leaves out rather than cut.
        let turtle = try await Self.result("turtle", "VISUAL_MEDIA#1", in: catalog)
        #expect(turtle.hit.matchedField == .caption)
        let caption = String(try #require(turtle.matchedSnippet(lead: 32)).characters)
        #expect(caption.hasPrefix(ellipsis + "the building at the top of Turtle Island"), "\(caption)")
    }

    @Test func aMatchedLineComesWholeAndFromNearItsMatch() async throws {
        // A row shows the whole line when it fits the row's lines, which the view measures, and
        // the window otherwise. These are the two it picks from.
        let catalog = try await EnglishCatalog.shared.catalog()
        let kit = try await Self.result("kit", "TOOL#181", in: catalog)
        #expect(kit.hit.matchedField == .title)
        let line = try #require(kit.matchedLine(lead: 8))
        #expect(String(line.whole.characters) == "Kraken Distillation Kit")
        // "Kit" is 20 characters in, and no word starts in the 8 before it.
        #expect(line.windowed.map { String($0.characters) } == MatchedLine.ellipsis + "Kit")
        // Within the lead, the whole line shows the match: no window.
        #expect(try #require(kit.matchedLine(lead: 20)).windowed == nil)
        let game = try await Self.result("war", "GAME#7", in: catalog)
        let war = try #require(game.matchedLine(lead: 8))
        #expect(String(war.whole.characters) == "black ops cold war")
        #expect(war.windowed.map { String($0.characters) } == MatchedLine.ellipsis + "cold war")
        // A long title, a quote of VISUAL_MEDIA#212, and its window.
        let quote = try await Self.result("david savage", "VISUAL_MEDIA#212", in: catalog)
        let quoted = try #require(quote.matchedLine(lead: 8))
        let windowed = String(try #require(quoted.windowed).characters)
        #expect(windowed.hasPrefix(MatchedLine.ellipsis + "name is David Savage"), "\(windowed)")
        // The ellipsis is joined to the word after it, so that no line ends with it.
        #expect(MatchedLine.ellipsis.unicodeScalars.map(\.value) == [0x2026, 0x2060])
    }

    @Test func theSearchLabelExampleFindsLabelsInEnglish() async throws {
        // The intro suggests "teddy bear" while English is active; its Italian counterpart is
        // checked in theActiveLanguageCanChange.
        let catalog = try await EnglishCatalog.shared.catalog()
        let top = try await Catalogs.hits("teddy bear", limit: 10, in: catalog)
        #expect(top.filter { $0.matchedField == .keywords }.count >= 8, "\(top.map(\.id))")
    }

    /// The presented result of `rawID` among the hits of `query`.
    private static func result(_ query: String, _ rawID: String, in catalog: CatalogSearch) async throws -> CatalogResult {
        let hits = try await Catalogs.hits(query, in: catalog)
        let hit = try #require(hits.first { $0.id == id(rawID) }, "\(rawID) is not a hit of \"\(query)\"")
        return try #require(await catalog.results(for: [hit]).first)
    }

    @Test func rowsAreReadBackAsStored() async throws {
        let catalog = try await EnglishCatalog.shared.catalog()
        let rows = try await catalog.rows(for: [id("TOOL#62"), id("MAP#33"), id("VISUAL_MEDIA#257"), id("GAME#999")])
        #expect(rows[id("TOOL#62")]?.value(of: "name") == "aw.infection.easter.egg.infected.meat.tool.name")
        #expect(rows[id("MAP#33")]?.value(of: "game") == "black ops")
        #expect(rows[id("VISUAL_MEDIA#257")]?.value(of: "searchLabel")?.hasSuffix(".search.label") == true)
        // Context the detail shows, not indexed.
        #expect(rows[id("VISUAL_MEDIA#257")]?.value(of: "gallery") == "polar peak")
        #expect(rows[id("VISUAL_MEDIA#257")]?.value(of: "tab") == "music")
        #expect(rows[id("GAME#999")] == nil)
    }

    @Test func aResultNamesWhereItSitsAndHowItMatched() async throws {
        let catalog = try await EnglishCatalog.shared.catalog()
        let tool = try await Self.result("meat is murder", "TOOL#62", in: catalog)
        // Tab, map and game, as String(localized:) shows them: none is translated.
        #expect(tool.context(strings: catalog.strings, language: "en") == "easter egg · infection · advanced warfare")
        #expect(tool.matchDescription.hasPrefix("title · en · "), "\(tool.matchDescription)")
        #expect(tool.matchDescription.contains("lexical"), "\(tool.matchDescription)")

        // A row listed for an empty query matched no field.
        var games = TableFilter()
        games.only(.game)
        let listed = try #require(try await Catalogs.hits("", games, limit: 1, in: catalog).first)
        let game = try #require(await catalog.results(for: [listed]).first)
        #expect(game.matchDescription.hasPrefix("listed · "), "\(game.matchDescription)")
    }

    @Test func aDumpWithoutAColumnIsRefused() async throws {
        // SQLite reads a double-quoted name that matches no column as a string. Without the
        // check, every game of this copy would be indexed with the studio "studio".
        let copy = try Self.copyOfTheDump(#"ALTER TABLE "GAME" RENAME COLUMN "studio" TO "developer""#)
        defer { try? FileManager.default.removeItem(at: copy) }
        await #expect(throws: CatalogError.missingColumns(["GAME.studio"])) {
            _ = try await CatalogSearch.open(dump: copy, strings: CatalogStrings(), locale: Locale(identifier: "en"))
        }
    }

    @Test func aColumnIsFoundAsSQLiteFindsIt() async throws {
        // SQLite finds a column whatever the case of its name, and reads a generated column like
        // a stored one, though table_info leaves it out. GAME.studio as a generated "Studio" is
        // both, and the dump is searched through it.
        let copy = try Self.copyOfTheDump(
            #"ALTER TABLE "GAME" RENAME COLUMN "studio" TO "studio_stored""#,
            #"ALTER TABLE "GAME" ADD COLUMN "Studio" TEXT GENERATED ALWAYS AS ("studio_stored") VIRTUAL"#
        )
        defer { try? FileManager.default.removeItem(at: copy) }
        let catalog = try await CatalogSearch.open(dump: copy, strings: CatalogStrings(), locale: Locale(identifier: "en"))
        let game = try #require(await catalog.service.document(for: id("GAME#7")))
        #expect(game.keywords == ["treyarch"])
    }

    /// A copy of the bundled dump, changed by `statements`, in the temporary directory.
    private static func copyOfTheDump(_ statements: String...) throws -> URL {
        let bundled = try #require(Bundle.main.url(forResource: "ztron_dump", withExtension: "sqlite3"))
        let copy = FileManager.default.temporaryDirectory.appending(path: "drift-\(UUID().uuidString).sqlite3")
        try FileManager.default.copyItem(at: bundled, to: copy)
        var database: OpaquePointer?
        var failure: String?
        if sqlite3_open_v2(copy.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK {
            for statement in statements where failure == nil {
                if sqlite3_exec(database, statement, nil, nil, nil) != SQLITE_OK {
                    failure = "\(statement): \(String(cString: sqlite3_errmsg(database)))"
                }
            }
        } else {
            failure = "The copy of the dump did not open"
        }
        sqlite3_close(database)
        if failure != nil { try? FileManager.default.removeItem(at: copy) }
        try #require(failure == nil, "\(failure ?? "")")
        return copy
    }

    // MARK: Languages

    @Test func theActiveLanguageCanChange() async throws {
        let catalog = try await Catalogs.open(locale: Locale(identifier: "en"))
        #expect(await catalog.displayLanguage() == "en")
        await catalog.service.setLocale(Locale(identifier: "it"))
        #expect(await catalog.displayLanguage() == "it")

        let document = try #require(await catalog.service.document(for: id("TOOL#62")))
        #expect(document.title == "Carne Infetta")
        let hit = try #require(try await Catalogs.hits("carne infetta", in: catalog).first { $0.id == id("TOOL#62") })
        #expect(hit.matchedField == .title)
        #expect(hit.matchedLanguage == "it")

        // The intro's search-label example while Italian is active.
        let top = try await Catalogs.hits("orsacchiotto", limit: 10, in: catalog)
        #expect(top.filter { $0.matchedField == .keywords }.count >= 8, "\(top.map(\.id))")
    }

    @Test func aSystemLocaleChangeLeavesTheIndexAlone() async throws {
        // The language menu owns the active language (followsSystemLocale: false). An engine
        // that followed the system would rebuild the index in the system's language when the
        // locale changes, so the index is opened in the other language.
        let system = CatalogStrings().language(matching: Locale.current.identifier)
        let other = system == "en" ? "it" : "en"
        let catalog = try await Catalogs.open(locale: Locale(identifier: other))
        // The engine starts observing the system locale with its first query.
        _ = try await Catalogs.hits("kino der toten", in: catalog)
        // A rebuild swaps the index's languages only when it ends, so the wait is scaled to two
        // rebuilds measured here.
        let roundTrip = await ContinuousClock().measure {
            await catalog.service.setLocale(Locale(identifier: system))
            await catalog.service.setLocale(Locale(identifier: other))
        }
        try #require(await catalog.displayLanguage() == other)
        NotificationCenter.default.post(name: NSLocale.currentLocaleDidChangeNotification, object: nil)
        try await Task.sleep(for: max(.seconds(3), roundTrip * 3))
        #expect(await catalog.displayLanguage() == other)
    }
}

/// The screen's model, as the app drives it.
@MainActor
@Suite("The screen's model", .serialized)
struct SearchModelTests {
    @Test func aRebuildKeepsTheRowsShownUntilItEnds() async throws {
        let model = SearchModel()
        await model.start()
        try #require(model.status == .ready)
        // A page of the old index on screen, with more to come: the listing of the tools.
        model.filter.only(.tool)
        try await Self.waitUntil { !model.isSearching && !model.results.isEmpty }
        try #require(model.hasMore)
        let shown = model.results.map(\.id)
        let list = model.revision
        let (first, second) = Self.languages(other: model.displayLanguage)

        // The list has just reached the row that loads the next page, and its load is under way
        // when the language is picked.
        model.loadNextPage()
        model.setLanguage(first)
        #expect(model.status == .reindexing)
        #expect(model.pendingLanguage == first.code)
        // One rebuild at a time: a pick made during the rebuild is ignored.
        model.setLanguage(second)
        #expect(model.language == first)
        // The rows stay for as long as the rebuild runs, and so do their count ("30 of 35
        // rows"), the row that loads the next page, and their list, which keeps its place. No
        // page of the old index joins them: neither the load under way at the pick nor one asked
        // for during the rebuild. The search that closes the rebuild starts a new list.
        model.loadNextPage()
        try await Self.duringTheRebuild(of: model) {
            try #require(model.results.map(\.id) == shown)
            try #require(model.hasMore)
            try #require(model.revision == list)
        }

        try await Self.waitUntil { model.status == .ready && !model.isSearching }
        #expect(model.language == first)
        #expect(model.displayLanguage == first.code)
        #expect(model.pendingLanguage == nil)
        // The search that closes the rebuild lists the tools again, in a new list, from the top.
        #expect(model.revision != list)
        #expect(model.results.count == SearchModel.pageSize)
        #expect(model.results.allSatisfy { $0.table == .tool })
        #expect(model.hasMore)
    }

    @Test func aQueryTypedDuringARebuildWaitsForTheNewIndex() async throws {
        let model = SearchModel()
        await model.start()
        try #require(model.status == .ready)
        model.filter.only(.tool)
        try await Self.waitUntil { !model.isSearching && !model.results.isEmpty }
        let (first, _) = Self.languages(other: model.displayLanguage)

        model.setLanguage(first)
        // The rows of the old index don't answer a query typed during the rebuild: they go at
        // once, and the query waits for the new index.
        model.text = "carne infetta"
        #expect(model.results.isEmpty)
        #expect(model.isSearching)
        try await Self.duringTheRebuild(of: model) {
            try #require(model.results.isEmpty)
            try #require(model.isSearching)
        }

        try await Self.waitUntil { model.status == .ready && !model.isSearching }
        // Answered from the new index: TOOL#62's Italian string is its title under Italian and
        // feeds the low-weight localizedAlt under English.
        #expect(model.results.allSatisfy { $0.table == .tool })
        let tool = try #require(model.results.first { $0.id == SearchableID("TOOL#62") })
        #expect(tool.hit.matchedField == (first == .italian ? .title : .localizedAlt))
    }

    @Test func aFilterChangedDuringARebuildWaitsForTheNewIndex() async throws {
        let model = SearchModel()
        await model.start()
        try #require(model.status == .ready)
        model.text = "carne infetta"
        try await Self.waitUntil { !model.isSearching && !model.results.isEmpty }
        let shown = model.results.map(\.id)
        let (first, _) = Self.languages(other: model.displayLanguage)

        model.setLanguage(first)
        #expect(model.results.map(\.id) == shown)
        // Nor do they answer a filter changed during the rebuild.
        model.filter.only(.tool)
        #expect(model.results.isEmpty)
        #expect(model.isSearching)
        try await Self.duringTheRebuild(of: model) {
            try #require(model.results.isEmpty)
            try #require(model.isSearching)
        }

        try await Self.waitUntil { model.status == .ready && !model.isSearching }
        #expect(!model.results.isEmpty)
        #expect(model.results.allSatisfy { $0.table == .tool })
        let tool = try #require(model.results.first { $0.id == SearchableID("TOOL#62") })
        #expect(tool.hit.matchedField == (first == .italian ? .title : .localizedAlt))
    }

    @Test func aPickMadeBeforeTheQueryIsAnsweredDropsTheRowsShown() async throws {
        let model = SearchModel()
        await model.start()
        try #require(model.status == .ready)
        model.text = "treyarch"
        try await Self.waitUntil { !model.isSearching && !model.results.isEmpty }
        // A newer query, not answered yet: typing holds it back for 120 milliseconds.
        model.text = "kino der toten"
        try #require(model.isSearching)
        let (first, _) = Self.languages(other: model.displayLanguage)

        model.setLanguage(first)
        // The rows on screen answer "treyarch", not the text in the field: they go, and the
        // query waits for the new index.
        #expect(model.results.isEmpty)
        #expect(model.isSearching)
        try await Self.duringTheRebuild(of: model) {
            try #require(model.results.isEmpty)
            try #require(model.isSearching)
        }

        try await Self.waitUntil { model.status == .ready && !model.isSearching }
        // The two maps of that name lead.
        #expect(Set(model.results.prefix(3).map(\.id)).isSuperset(of: [SearchableID("MAP#33"), SearchableID("MAP#50")]))
    }

    @Test func aPickThatResolvesToTheActiveLanguageRebuildsNothing() async throws {
        // The model starts on System; picking the language System resolved to reads the same
        // strings, so it keeps the index and the rows.
        let model = SearchModel()
        await model.start()
        try #require(model.status == .ready)
        model.text = "treyarch"
        try await Self.waitUntil { !model.isSearching && !model.results.isEmpty }
        let shown = model.results.map(\.id)
        let same = try #require(SearchLanguage(code: model.displayLanguage))
        model.setLanguage(same)
        #expect(model.language == same)
        #expect(model.status == .ready)
        #expect(model.pendingLanguage == nil)
        #expect(model.results.map(\.id) == shown)
    }

    @Test func aListingPagesThroughItsTable() async throws {
        let model = SearchModel()
        await model.start()
        try #require(model.status == .ready)
        model.filter.only(.visualMedia)
        try await Self.waitUntil { !model.isSearching && !model.results.isEmpty }
        #expect(model.results.count == SearchModel.pageSize)
        #expect(model.hasMore)
        model.loadNextPage()
        try await Self.waitUntil { model.results.count > SearchModel.pageSize }
        #expect(model.results.count == 2 * SearchModel.pageSize)
        #expect(Set(model.results.map(\.id)).count == model.results.count)
        #expect(model.results.allSatisfy { $0.table == .visualMedia })
    }

    /// The language to pick for a rebuild, the one that `displayLanguage` is not, and the other.
    private static func languages(other displayLanguage: String) -> (SearchLanguage, SearchLanguage) {
        displayLanguage == "en" ? (.italian, .english) : (.english, .italian)
    }

    /// Runs `check` every 10 milliseconds for as long as `model` rebuilds its index, from now,
    /// and for at most `timeout`.
    private static func duringTheRebuild(
        of model: SearchModel,
        timeout: Duration = .seconds(30),
        _ check: () throws -> Void
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        try #require(model.status == .reindexing, "No rebuild runs")
        repeat {
            try check()
            try #require(clock.now < deadline, "Timed out")
            try await Task.sleep(for: .milliseconds(10))
        } while model.status == .reindexing
    }

    /// Checks `condition` until it holds, for at most `timeout`.
    private static func waitUntil(timeout: Duration = .seconds(30), _ condition: () -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while !condition() {
            try #require(clock.now < deadline, "Timed out")
            try await Task.sleep(for: .milliseconds(50))
        }
    }
}

@Suite("ZombieTron's catalog")
struct CatalogStringsTests {
    let strings = CatalogStrings()

    @Test func theDevelopmentLanguageComesFirst() {
        #expect(strings.languages.first == "en")
        #expect(strings.languages.contains("it"))
    }

    @Test func aValueIsAKeyWhenTheCatalogTranslatesIt() {
        #expect(strings.isTranslated("side quests"))
        #expect(strings.isTranslated("aw.infection.easter.egg.infected.meat.tool.name"))
        #expect(!strings.isTranslated("kino der toten"))
        #expect(!strings.isTranslated("skull locations"))
    }

    @Test func aValueIsShownLikeStringLocalizedShowsIt() {
        #expect(strings.display("aw.infection.easter.egg.infected.meat.tool.name", language: "it") == "Carne Infetta")
        #expect(strings.display("side quests", language: "en") == "Side Quests")
        #expect(strings.display("kino der toten", language: "it") == "kino der toten")
    }

    @Test func aTagIsMatchedToALanguageOfTheCatalog() {
        #expect(strings.language(matching: "it-IT") == "it")
        #expect(strings.language(matching: "en_GB") == "en")
        #expect(strings.language(matching: "fr-FR") == "en")
    }
}

@Suite("What a row shows")
struct PresentationTests {
    /// Where the window of `line` starts, as an offset, for the match at `word`.
    private func start(_ line: String, at word: String, lead: Int) throws -> Int {
        let text = Substring(line)
        let match = try #require(text.range(of: word)).lowerBound
        return text.distance(from: text.startIndex, to: CatalogResult.windowStart(in: text, match: match, lead: lead))
    }

    @Test func aWindowStartsAtTheFirstWordWithinTheLead() throws {
        let line = "trappola giro porta orsacchiotto seduto"   // the match is 20 characters in
        #expect(try start(line, at: "orsacchiotto", lead: 11) == 9)   // on the start of "giro"
        #expect(try start(line, at: "orsacchiotto", lead: 12) == 9)   // on the space before it
        #expect(try start(line, at: "orsacchiotto", lead: 13) == 9)   // inside "trappola"
        #expect(try start(line, at: "orsacchiotto", lead: 9) == 14)   // inside "giro": on to "porta"
        #expect(try start(line, at: "orsacchiotto", lead: 0) == 20)
    }

    @Test func aWindowInsideOneWordStartsAtTheMatch() throws {
        #expect(try start("Distillazione Kraken", at: "Kraken", lead: 12) == 14)
        #expect(try start("supercalifragilistic   match", at: "match", lead: 10) == 23)
    }

    @Test func anIdentifierBreaksAfterItsSeparators() {
        let key = "bo3.de.wonder_weapons+x"
        #expect(key.breakableAtSeparators == "bo3.\u{200B}de.\u{200B}wonder_\u{200B}weapons+\u{200B}x")
        #expect(key.breakableAtSeparators.replacingOccurrences(of: "\u{200B}", with: "") == key)
        #expect("kino der toten".breakableAtSeparators == "kino der toten")
        // And where a camel-case word starts, but not inside a run of capitals.
        #expect("localizedAlt".breakableAtSeparators == "localized\u{200B}Alt")
        #expect("VISUAL_MEDIA#2525".breakableAtSeparators == "VISUAL_\u{200B}MEDIA#2525")
        #expect("radiator.searchLabel".breakableAtSeparators == "radiator.\u{200B}search\u{200B}Label")
    }
}
