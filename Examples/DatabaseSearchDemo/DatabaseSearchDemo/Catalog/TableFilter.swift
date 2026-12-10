import Foundation

/// The table filter: include or exclude each table, or let every table through.
///
/// The filter becomes the engine's kind constraint, ``kinds``:
///
/// | Filter                          | `SearchQuery.kinds`          | Searches                 |
/// | ------------------------------- | ---------------------------- | ------------------------ |
/// | Passthrough                     | `nil`                        | every table, unfiltered  |
/// | Some tables included            | the included tables          | those tables only        |
/// | Every table excluded            | `[]`                         | nothing                  |
///
/// Passthrough is not the same as "every table included". `nil` puts no constraint on the query,
/// while a set of tables is a constraint every hit must meet, and the engine treats a query that
/// carries a constraint as something to search for even without text: with an empty query, the
/// passthrough matches nothing, while a set of tables lists every row of those tables. (The
/// listing is complete because ``CatalogSearch`` sizes the engine's limits to the dump.)
///
/// Turning the passthrough on keeps the choice of tables, which applies again once it is off.
struct TableFilter: Hashable, Sendable {
    /// The passthrough option: when on, the filter constrains nothing and ``included`` is ignored.
    var isPassthrough = true
    /// The tables a query searches when the passthrough is off.
    var included: Set<CatalogTable> = Set(CatalogTable.allCases)

    /// What the filter hands the engine: `nil` constrains nothing; a set restricts the hits to
    /// those tables, and an empty one to none.
    var kinds: Set<CatalogTable>? {
        isPassthrough ? nil : included
    }

    /// `true` when rows of `table` can be hits.
    func lets(_ table: CatalogTable) -> Bool {
        kinds?.contains(table) ?? true
    }

    /// Includes `table` if it was excluded, excludes it if it was included, and turns the
    /// passthrough off so the choice applies.
    mutating func toggle(_ table: CatalogTable) {
        isPassthrough = false
        if included.contains(table) {
            included.remove(table)
        } else {
            included.insert(table)
        }
    }

    /// Searches `table` alone.
    mutating func only(_ table: CatalogTable) {
        isPassthrough = false
        included = [table]
    }

    /// Searches every table, through the filter rather than around it.
    mutating func includeAll() {
        isPassthrough = false
        included = Set(CatalogTable.allCases)
    }

    /// The tables in their canonical order.
    static func ordered(_ tables: Set<CatalogTable>) -> [CatalogTable] {
        CatalogTable.allCases.filter(tables.contains)
    }

    /// The constraint the engine receives, spelled out.
    var summary: String {
        guard let kinds else {
            return "kinds = nil · passthrough: no table constraint"
        }
        guard !kinds.isEmpty else {
            return "kinds = [] · every table excluded: nothing can match"
        }
        let names = Self.ordered(kinds).map(\.rawValue).joined(separator: ", ")
        let excluded = CatalogTable.allCases.filter { !kinds.contains($0) }.map(\.rawValue)
        guard !excluded.isEmpty else {
            return "kinds = [\(names)]"
        }
        return "kinds = [\(names)] · excluded: \(excluded.joined(separator: ", "))"
    }
}
