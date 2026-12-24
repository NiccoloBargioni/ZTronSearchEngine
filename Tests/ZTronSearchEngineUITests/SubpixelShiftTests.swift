import SwiftUI
import XCTest
import ZTronSearchFixtures
@testable import ZTronSearchEngineUI

/// The tokens' sub-pixel shift after typed text in a right-to-left row (experiment A, measured
/// in the parity host on iOS 17.5).
@MainActor
final class SubpixelShiftTests: XCTestCase {
    typealias Field = ZTronSearchField<CatalogSchema>

    private func shift(
        interface: LayoutDirection = .rightToLeft, row: LayoutDirection = .rightToLeft, hasTokens: Bool = true, text: String = "map",
        placed: ZTronPlacedText? = ZTronPlacedText(text: "map", width: 100.0 / 3), bold: Bool = false, advance: CGFloat? = 33.2529
    ) -> CGFloat {
        Field.tokenSubpixelShift(
            interface: interface, rowDirection: row, hasTokens: hasTokens, text: text, placed: placed, boldText: bold, scale: 3
        ) { _ in advance }
    }

    func testTheTokensMoveBackByWhatThePixelRoundingAddedToTheText() {
        // 17.5, `type` "typed": the reference's token at 272.9196, the clone's at 273.00.
        XCTAssertEqual(shift(), 100.0 / 3 - 33.2529, accuracy: 1e-6)
        XCTAssertEqual(shift(), 0.0804, accuracy: 0.0001)
        // `token-overflow` "typed": "x" 8.4834 pt laid out as 8.6667.
        XCTAssertEqual(shift(text: "x", placed: ZTronPlacedText(text: "x", width: 26.0 / 3), advance: 8.4834), 0.1833, accuracy: 0.0001)
    }

    func testOnlyARightToLeftRowWithTokensAndTextUnderARightToLeftInterfaceMoves() {
        XCTAssertEqual(shift(interface: .leftToRight, row: .leftToRight), 0)
        XCTAssertEqual(shift(row: .leftToRight), 0, "a host-set Latin paragraph puts the tokens before the text")
        XCTAssertEqual(shift(hasTokens: false), 0)
        XCTAssertEqual(shift(text: ""), 0)
        XCTAssertEqual(shift(bold: true), 0, "under Bold Text SwiftUI draws another weight than the one measured")
    }

    func testAWidthLaidOutForOtherTextOrNotARoundingIsNotUsed() {
        XCTAssertEqual(shift(placed: ZTronPlacedText(text: "ma", width: 25)), 0, "the width of the text before the last keystroke")
        XCTAssertEqual(shift(placed: nil), 0)
        XCTAssertEqual(shift(advance: nil), 0)
        XCTAssertEqual(shift(advance: 100.0 / 3), 0, "a text that ends on a pixel")
        XCTAssertEqual(shift(advance: 30), 0, "more than a pixel apart: another font, not a rounding")
        XCTAssertEqual(shift(advance: 34), 0)
    }

    func testCoreTextMeasuresTheUnroundedAdvanceOfTheSystemFont() throws {
        let map = try XCTUnwrap(ZTronTextAdvance.width(of: "map", size: 17, weight: .regular))
        XCTAssertEqual(map, 33.25, accuracy: 1.5)
        // Off the pixel grid: a rounded advance would leave nothing for the shift to correct.
        let pixels = map * 3
        XCTAssertGreaterThan(abs(pixels - pixels.rounded()), 0.05, "the advance is not rounded to a pixel")
        #if os(iOS)
        XCTAssertEqual(map, 33.2529, accuracy: 0.001, "CoreText on 17.5 and 18.6")
        #endif
        XCTAssertNil(ZTronTextAdvance.width(of: "", size: 17, weight: .regular))
        let medium = try XCTUnwrap(ZTronTextAdvance.width(of: "map", size: 17, weight: .medium))
        XCTAssertGreaterThan(medium, map, "a heavier weight sets wider")
        XCTAssertEqual(ZTronTextAdvance.coreTextWeight(.regular), 0)
        XCTAssertEqual(ZTronTextAdvance.coreTextWeight(.medium), 0.23)
    }
}
