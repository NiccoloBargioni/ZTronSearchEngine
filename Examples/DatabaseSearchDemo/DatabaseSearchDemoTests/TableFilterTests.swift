import Testing
@testable import DatabaseSearchDemo

@Suite("Table filter")
struct TableFilterTests {
    @Test func startsAsAPassthrough() {
        let filter = TableFilter()
        #expect(filter.isPassthrough)
        #expect(filter.kinds == nil)
        #expect(CatalogTable.allCases.allSatisfy { filter.lets($0) })
    }

    @Test func togglingATableEngagesTheFilter() {
        var filter = TableFilter()
        filter.toggle(.map)
        #expect(!filter.isPassthrough)
        #expect(filter.kinds == [.game, .tool, .visualMedia])
        #expect(!filter.lets(.map))
        filter.toggle(.map)
        #expect(filter.kinds == Set(CatalogTable.allCases))
    }

    @Test func excludingEveryTableLetsNothingThrough() {
        var filter = TableFilter()
        for table in CatalogTable.allCases {
            filter.toggle(table)
        }
        #expect(filter.kinds == [])
        #expect(CatalogTable.allCases.allSatisfy { !filter.lets($0) })
    }

    @Test func thePassthroughBypassesTheChoiceAndKeepsIt() {
        var filter = TableFilter()
        filter.only(.tool)
        #expect(filter.kinds == [.tool])
        filter.isPassthrough = true
        #expect(filter.kinds == nil)
        #expect(filter.included == [.tool])
        filter.isPassthrough = false
        #expect(filter.kinds == [.tool])
    }

    @Test func includingEveryTableIsAConstraintNotThePassthrough() {
        var filter = TableFilter()
        filter.only(.game)
        filter.includeAll()
        #expect(!filter.isPassthrough)
        #expect(filter.kinds == Set(CatalogTable.allCases))
    }

    @Test func theSummarySpellsOutTheConstraint() {
        var filter = TableFilter()
        #expect(filter.summary == "kinds = nil · passthrough: no table constraint")
        filter.toggle(.map)
        #expect(filter.summary == "kinds = [GAME, TOOL, VISUAL_MEDIA] · excluded: MAP")
        filter.includeAll()
        #expect(filter.summary == "kinds = [GAME, MAP, TOOL, VISUAL_MEDIA]")
        filter.only(.visualMedia)
        filter.toggle(.visualMedia)
        #expect(filter.summary == "kinds = [] · every table excluded: nothing can match")
    }
}

@Suite("Searchable IDs")
struct SearchableIDTests {
    @Test func anIDNamesATableAndARow() throws {
        let parsed = try #require(CatalogRow.parse(.init("VISUAL_MEDIA#257")))
        #expect(parsed.0 == .visualMedia)
        #expect(parsed.1 == 257)
        #expect(CatalogRow(table: .tool, rowID: 62, values: []).id.rawValue == "TOOL#62")
    }

    @Test func anIDOutsideTheFourTablesIsNotARow() {
        #expect(CatalogRow.parse(.init("TAB#1")) == nil)
        #expect(CatalogRow.parse(.init("TOOL#")) == nil)
        #expect(CatalogRow.parse(.init("TOOL")) == nil)
    }
}
