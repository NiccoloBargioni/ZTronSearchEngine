import Foundation
import SQLite
import ZTronSearchEngine
import ZTronSearchEngineSQLite

/// The engine side of the demo: the ZTron dump opened read-only, one table source per searched
/// table, and one search context over the four of them.
struct CatalogSearch: Sendable {
    /// The SQL function a `.keyOrText` column asks, row by row, whether the catalog translates
    /// its value.
    static let isTranslatedFunction = "ztron_is_translated"

    let service: SearchService<CatalogSchema>
    let connection: SQLiteSearchConnection
    let strings: CatalogStrings
    /// Rows per table, counted when the dump is opened.
    let counts: [CatalogTable: Int]

    /// How the engine ranks the dump: its default profile, with length normalization almost off
    /// for titles and keywords.
    ///
    /// BM25F compares the length of a field with its average over every document, and most
    /// documents have neither field: of the sample's 283 visual media rows, 5 resolve a title and
    /// 50 a search label. The average title is under a word, so under the default `b` (0.5 for
    /// titles, 0.3 for keywords) every real title counts as about 5 times as long, and every
    /// keyword about 3 times, as it would against the average of the documents that have the
    /// field: the map named "mob of the dead" ranks 7th in English and 5th in Italian, below the
    /// captions that mention it. A small `b` still puts the shorter of two matching titles first
    /// ("black ops" before "black ops 2").
    static let profile: RankingProfile = {
        var profile = RankingProfile.default
        profile.bm25.b[.title] = 0.05
        profile.bm25.b[.keywords] = 0.05
        return profile
    }()

    /// Opens the dump at `dump`, reads its four tables and returns once they are indexed.
    ///
    /// Throws ``CatalogError`` when the dump lacks a column the demo reads, or when the index
    /// ends up without a row of the dump.
    static func open(
        dump: URL,
        strings: CatalogStrings,
        locale: Locale,
        profile: RankingProfile = CatalogSearch.profile
    ) async throws -> CatalogSearch {
        let connection = try await SQLiteSearchDatabase().connect(.file(dump, readonly: true))

        // `ztron_is_translated("name")` is 1 when the catalog translates the value. A
        // `.perRow` field treats the value as a key then, and as text otherwise.
        try await connection.withConnection { database in
            database.createFunction(isTranslatedFunction, argumentCount: 1, deterministic: true) { arguments in
                guard let argument = arguments.first, let value = argument as? String else { return Int64(0) }
                return strings.isTranslated(value) ? Int64(1) : Int64(0)
            }
        }
        // SQLite reads a double-quoted name that matches no column as a string, so a missing
        // column would fail nothing: every row would hold the column's name.
        let missing = try await missingColumns(in: connection)
        guard missing.isEmpty else { throw CatalogError.missingColumns(missing) }
        let counts = try await rowCounts(in: connection)

        let context = SearchContext<CatalogSchema>(
            id: "ztron-dump",
            sources: [.database(connection, CatalogTable.allCases.map(\.source))],
            strategy: .indexed,
            localizedStrings: strings.resolver,
            indexStorage: .inMemory
        )
        let configuration = SearchEngineConfiguration(
            locale: locale,
            // The language menu sets the active language. Following the system's would rebuild
            // the index behind the screen's back.
            followsSystemLocale: false,
            // Every language a key resolves in is searchable: the active one through the main
            // fields, the others through the low-weight `localizedAlt` field.
            secondaryLanguages: .all,
            reranking: .off,
            // One character is a query too. The engine never finds a query with a kind
            // constraint too short, so with the default of 2, Passthrough would find nothing for
            // "6" while a table filter finds "black ops 6".
            minimumQueryLength: 1,
            limits: limits(forRows: counts.values.reduce(0, +))
        )
        let service = SearchService(context: context, profile: profile, configuration: configuration)
        await service.waitUntilReady()
        // A table the engine fails to read is reported to a diagnostics sink and left out of
        // the index; the demo installs none, so it checks that every row has its document.
        let indexed = await service.count
        let stored = counts.values.reduce(0, +)
        guard indexed == stored else { throw CatalogError.rowsNotIndexed(indexed: indexed, stored: stored) }
        return CatalogSearch(service: service, connection: connection, strings: strings, counts: counts)
    }

    /// The engine's limits, raised to the size of the dump.
    ///
    /// By default a query keeps its best 200 hits: an empty query under a table filter would
    /// list the first 200 rows of the tables and stop, 200 of the sample's 283 visual media rows
    /// under Only Visual Media. The last word of a query also matches the words it starts, but by
    /// default only its 32 most frequent completions across every table, whatever the table
    /// filter: "s" under Only Games would find no game, since in the sample "sledgehammer" is the
    /// 64th word that s completes. (The most completions any prefix has there is 184, for "s".)
    /// With these limits as large as the dump, every row with a word of the query, or a word its
    /// last word starts, can be paged to. Typo corrections keep the engine's cap of 8 per word.
    static func limits(forRows rows: Int) -> SearchLimits {
        var limits = SearchLimits.default
        limits.lexicalCandidates = max(limits.lexicalCandidates, rows)
        limits.fusionEntriesPerChannel = max(limits.fusionEntriesPerChannel, rows)
        limits.retainedHits = max(limits.retainedHits, rows)
        limits.prefixExpansions = max(limits.prefixExpansions, rows)
        return limits
    }

    /// The query of a text and a table filter.
    func query(_ text: String, filter: TableFilter, limit: Int) -> SearchQuery<CatalogSchema> {
        var query = SearchQuery<CatalogSchema>(text: text, kinds: filter.kinds)
        query.limit = limit
        return query
    }

    /// The catalog language the active locale of the index reads in.
    func displayLanguage() async -> String {
        strings.language(matching: await service.resolvedLanguages.active)
    }

    /// The columns of ``CatalogTable/columns`` the dump behind `connection` lacks, as
    /// `TABLE.column`.
    ///
    /// A column is there when SQLite would find it by its name. `table_xinfo` also lists the
    /// generated and hidden columns that `table_info` leaves out, and `NOCASE` compares names as
    /// SQLite does, regardless of ASCII case.
    static func missingColumns(in connection: SQLiteSearchConnection) async throws -> [String] {
        try await connection.read { reader in
            var missing: [String] = []
            for table in CatalogTable.allCases {
                for column in table.columns {
                    let found = SearchSQL(
                        template: "SELECT 1 FROM pragma_table_xinfo(?) WHERE name = ? COLLATE NOCASE",
                        bindings: [.text(table.rawValue), .text(column.name)]
                    )
                    // No row, no value.
                    if try reader.scalar(found) == nil { missing.append(table.rawValue + "." + column.name) }
                }
            }
            return missing
        }
    }

    /// Rows per table of the dump behind `connection`.
    static func rowCounts(in connection: SQLiteSearchConnection) async throws -> [CatalogTable: Int] {
        try await connection.read { reader in
            var counts: [CatalogTable: Int] = [:]
            for table in CatalogTable.allCases {
                let count = try reader.scalar(SearchSQL(template: "SELECT COUNT(*) FROM " + SearchSQL.quote(table.rawValue)))
                if case .int(let value)? = count { counts[table] = Int(value) }
            }
            return counts
        }
    }

    /// The hits with what the views show of them: the indexed document and the stored row.
    func results(for hits: [SearchHit<CatalogTable>]) async -> [CatalogResult] {
        var documents: [SearchableID: SearchDocument] = [:]
        for hit in hits where documents[hit.id] == nil {
            documents[hit.id] = await service.document(for: hit.id)
        }
        let rows = (try? await rows(for: hits.map(\.id))) ?? [:]
        return hits.map { hit in
            CatalogResult(hit: hit, document: documents[hit.id], row: rows[hit.id])
        }
    }

    /// The stored values of the rows behind `ids`, in one read transaction of the boundary.
    func rows(for ids: [SearchableID]) async throws -> [SearchableID: CatalogRow] {
        var rowIDs: [CatalogTable: [Int64]] = [:]
        for id in ids {
            guard let (table, rowID) = CatalogRow.parse(id) else { continue }
            rowIDs[table, default: []].append(rowID)
        }
        let statements = rowIDs.map { table, rowIDs in (table, CatalogRow.select(from: table, rowIDs: rowIDs)) }
        guard !statements.isEmpty else { return [:] }
        return try await connection.read { reader in
            var rows: [SearchableID: CatalogRow] = [:]
            for (table, statement) in statements {
                for row in try reader.rows(statement) {
                    guard let parsed = CatalogRow(table: table, row: row) else { continue }
                    rows[parsed.id] = parsed
                }
            }
            return rows
        }
    }
}

/// Why a dump cannot be searched as the demo reads it.
enum CatalogError: Error, Equatable, CustomStringConvertible {
    /// Columns the demo reads that the dump lacks, as `TABLE.column`.
    case missingColumns([String])
    /// The index holds fewer documents than the dump has rows.
    case rowsNotIndexed(indexed: Int, stored: Int)

    var description: String {
        switch self {
        case .missingColumns(let columns):
            "The dump lacks \(columns.count == 1 ? "a column" : "columns") the demo reads: \(columns.joined(separator: ", "))."
        case .rowsNotIndexed(let indexed, let stored):
            "Only \(indexed) of the dump's \(stored) rows were indexed."
        }
    }
}

// MARK: - Table sources

extension CatalogTable {
    /// The table as the engine reads it: `SELECT rowid, rowid, <fields> FROM "<TABLE>"`, in
    /// pages, every row the searchable `"<TABLE>#<rowid>"` of this kind.
    var source: SearchTableSource<CatalogSchema> {
        SearchTableSource(
            table: .identifier(rawValue),
            id: "rowid",
            kind: self,
            fields: columns.compactMap(\.field)
        )
    }
}

extension CatalogColumn {
    /// The field of an indexed column, its value always read as a localization key: strictly for
    /// a `.key`, per row for a `.keyOrText`.
    var field: SearchStringField? {
        guard let role else { return nil }
        let column = SearchSQL.identifier(name)
        let encoding: SearchStringEncoding
        switch treatment {
        case .key:
            encoding = .localizedKey(table: CatalogStrings.table, bundle: .main)
        case .keyOrText:
            let isKey = SearchSQL(template: CatalogSearch.isTranslatedFunction + "(" + column.template + ")")
            encoding = .perRow(isKey: isKey, table: CatalogStrings.table, bundle: .main)
        }
        return SearchStringField(role: role, expression: column, encoding: encoding)
    }
}

// MARK: - Results

/// A row of the dump, as stored.
struct CatalogRow: Sendable, Hashable {
    let table: CatalogTable
    let rowID: Int64
    /// One value per column of `table.columns`, `nil` for NULL.
    let values: [String?]

    var id: SearchableID { SearchableID(table.rawValue + "#" + String(rowID)) }

    /// The stored value of `column`.
    func value(of column: String) -> String? {
        guard let index = table.columns.firstIndex(where: { $0.name == column }), index < values.count else { return nil }
        return values[index]
    }

    /// `"TOOL#62"` → (`.tool`, 62).
    static func parse(_ id: SearchableID) -> (CatalogTable, Int64)? {
        guard let separator = id.rawValue.lastIndex(of: "#"),
              let table = CatalogTable(rawValue: String(id.rawValue[..<separator])),
              let rowID = Int64(id.rawValue[id.rawValue.index(after: separator)...]) else { return nil }
        return (table, rowID)
    }

    /// `SELECT rowid, <columns> FROM "<TABLE>" WHERE rowid IN (…)`.
    static func select(from table: CatalogTable, rowIDs: [Int64]) -> SearchSQL {
        let columns = table.columns.map { SearchSQL.quote($0.name) }.joined(separator: ", ")
        let placeholders = Array(repeating: "?", count: rowIDs.count).joined(separator: ", ")
        return SearchSQL(
            template: "SELECT rowid, \(columns) FROM \(SearchSQL.quote(table.rawValue)) WHERE rowid IN (\(placeholders))",
            bindings: rowIDs.map(SearchBindingValue.int)
        )
    }

    init(table: CatalogTable, rowID: Int64, values: [String?]) {
        self.table = table
        self.rowID = rowID
        self.values = values
    }

    /// A row of ``select(from:rowIDs:)``.
    init?(table: CatalogTable, row: SearchRow) {
        guard case .int(let rowID)? = row.values.first ?? nil else { return nil }
        self.init(table: table, rowID: rowID, values: row.values.dropFirst().map { $0?.text })
    }
}

/// A hit, with the document the engine indexed for it and the row it came from.
struct CatalogResult: Sendable, Hashable, Identifiable {
    let hit: SearchHit<CatalogTable>
    let document: SearchDocument?
    let row: CatalogRow?

    var id: SearchableID { hit.id }
    var table: CatalogTable { hit.kind }
}

private extension SearchBindingValue {
    /// The value as the text a column holds.
    var text: String? {
        switch self {
        case .null: nil
        case .int(let value): String(value)
        case .real(let value): String(value)
        case .text(let value): value
        case .blob(let data): String(data: data, encoding: .utf8)
        }
    }
}
