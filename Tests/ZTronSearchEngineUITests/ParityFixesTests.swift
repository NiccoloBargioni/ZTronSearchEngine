import SwiftUI
import XCTest
import ZTronSearchFixtures
@testable import ZTronSearchEngineUI

/// What the parity runs of 2026-11-21 showed the field doing differently from the UIKit
/// reference, pinned as rules: the row's paragraph direction, one host report per selection
/// event, the caret move a host-made token change reports.
@MainActor
final class ParityFixesTests: XCTestCase {
    typealias Core = ZTronSearchFieldCore<CatalogSchema>

    private func token(_ label: String) -> CatalogToken {
        CatalogToken(kind: .kind(.map), text: label, systemImage: "tag")
    }

    private var textPolicies: Core.Policies {
        var policies = Core.Policies()
        policies.reportsTextSelection = true
        return policies
    }

    // MARK: Paragraph direction

    func testTheFirstStrongCharacterSetsTheRowsDirection() {
        XCTAssertEqual(ZTronBidi.paragraphDirection(of: "harbor"), .leftToRight)
        XCTAssertEqual(ZTronBidi.paragraphDirection(of: "\u{0628}\u{062D}\u{062B}"), .rightToLeft, "Arabic")
        XCTAssertEqual(ZTronBidi.paragraphDirection(of: "\u{05D7}\u{05D9}"), .rightToLeft, "Hebrew")
        XCTAssertEqual(ZTronBidi.paragraphDirection(of: "12 \u{0628}"), .rightToLeft, "digits and spaces are not strong")
        XCTAssertEqual(ZTronBidi.paragraphDirection(of: "\u{FFFC}map"), .leftToRight, "a token's object replacement is not strong")
        XCTAssertEqual(ZTronBidi.paragraphDirection(of: "map \u{0628}"), .leftToRight, "the first strong character wins")
        XCTAssertNil(ZTronBidi.paragraphDirection(of: ""))
        XCTAssertNil(ZTronBidi.paragraphDirection(of: "42 -"))
        XCTAssertEqual(ZTronBidi.paragraphDirection(of: "\u{200F}1"), .rightToLeft, "the right-to-left mark is strong")
    }

    // MARK: Right-to-left placement

    /// Measured on iOS 18.6 at the large size, right to left: the reference's clear button at
    /// x 5.33 where the mirror of its left-to-right place gives 5.67, its first token at 273.00
    /// where the mirror gives 272.67; on iOS 27.0 the clear button where the mirror puts it,
    /// the tokens ⅓ pt right of it again.
    /// Under right to left the reference's clear button is 16 px from the field's left edge
    /// at every content size (17.5 at 3x, the twelve sizes), where its left-to-right place is
    /// 17, 17, 17, 17, 15, 16, 16, 17, 16, 16, 16 and 15 px from the right edge: the image at
    /// the left of a slot as wide as the image rounded to the nearest whole point. The shift
    /// is the difference, toward the edge: a pixel away from it at the extra-large size and
    /// AX5, where the image is wider than its slot.
    func testTheClearButtonsSlotUnderRightToLeft() {
        typealias Field = ZTronSearchField<CatalogSchema>
        let sizes: [ZTronSearchFieldMetrics.ContentSize] = [
            .xSmall, .small, .medium, .large, .xLarge, .xxLarge, .xxxLarge,
            .accessibility1, .accessibility2, .accessibility3, .accessibility4, .accessibility5,
        ]
        let fromTheRight: [CGFloat] = [17, 17, 17, 17, 15, 16, 16, 17, 16, 16, 16, 15]
        for major in [17, 18] {
            for (size, mirrored) in zip(sizes, fromTheRight) {
                let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: size, displayScale: 3)
                XCTAssertEqual(metrics.clearButtonTrailing * 3, mirrored, accuracy: 0.001, "iOS \(major) \(size)")
                let shift = Field.clearButtonShift(metrics, layoutDirection: .rightToLeft, displayScale: 3)
                XCTAssertEqual((metrics.clearButtonTrailing - shift) * 3, 16, accuracy: 0.001, "iOS \(major) \(size)")
                XCTAssertEqual(Field.clearButtonShift(metrics, layoutDirection: .leftToRight, displayScale: 3), 0, "iOS \(major) \(size)")
            }
        }
        // The slot holds on 26 and 27 from left to right: 14⅓ pt from the trailing edge.
        for major in [26, 27] {
            for size in sizes {
                let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: size, displayScale: 3)
                let shift = Field.clearButtonShift(metrics, layoutDirection: .rightToLeft, displayScale: 3)
                XCTAssertEqual((metrics.clearButtonTrailing - shift) * 3, 43, accuracy: 0.001, "iOS \(major) \(size)")
            }
        }
        // A half goes down: AX4's 43.5 pt image at 2x, 5 pt from the trailing edge in a 43 pt slot.
        let half = ZTronSearchFieldMetrics.metrics(forMajorVersion: 17, contentSize: .accessibility4, displayScale: 2)
        XCTAssertEqual(half.clearButtonWidth, 43.5, accuracy: 0.001)
        XCTAssertEqual(half.clearButtonTrailing - Field.clearButtonShift(half, layoutDirection: .rightToLeft, displayScale: 2), 5.5, accuracy: 0.001)
    }

    func testRightToLeftPlacesFollowTheReferencesSlots() {
        let third: CGFloat = 1.0 / 3
        for (major, clear) in [(17, third), (18, third), (26, 0), (27, 0)] {
            let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: .large)
            XCTAssertEqual(ZTronSearchField<CatalogSchema>.clearButtonShift(metrics, layoutDirection: .rightToLeft), clear, accuracy: 0.001, "iOS \(major)")
            XCTAssertEqual(ZTronSearchField<CatalogSchema>.clearButtonShift(metrics, layoutDirection: .leftToRight), 0, "iOS \(major)")
            // At 2x ⅓ pt is no whole pixel: the iPad's reference draws the mirror (section 13.2).
            XCTAssertEqual(ZTronSearchField<CatalogSchema>.clearButtonShift(metrics, layoutDirection: .rightToLeft, displayScale: 2), 0, "iOS \(major) at 2x")
            XCTAssertEqual(ZTronSearchField<CatalogSchema>.clearButtonShift(metrics, layoutDirection: .rightToLeft, displayScale: 3), clear, accuracy: 0.001, "iOS \(major) at 3x")
            typealias Field = ZTronSearchField<CatalogSchema>
            XCTAssertEqual(Field.tokenShift(metrics, rowDirection: .rightToLeft, interfaceDirection: .rightToLeft, hasTokens: true), third, accuracy: 0.001, "iOS \(major)")
            XCTAssertEqual(Field.tokenShift(metrics, rowDirection: .rightToLeft, interfaceDirection: .rightToLeft, hasTokens: false), 0, "iOS \(major)")
            XCTAssertEqual(Field.tokenShift(metrics, rowDirection: .leftToRight, interfaceDirection: .leftToRight, hasTokens: true), 0, "iOS \(major)")
            // Host-set Latin under right to left: 3.00 pt before the token, 1.33 pt after it.
            let mixed = Field.tokenShift(metrics, rowDirection: .leftToRight, interfaceDirection: .rightToLeft, hasTokens: true)
            XCTAssertEqual(metrics.tokenLeadingInset - mixed, 3, accuracy: 0.001, "iOS \(major)")
            XCTAssertEqual(metrics.tokenTextSpacing + mixed, 4.0 / 3, accuracy: 0.001, "iOS \(major)")
        }
    }

    /// The caret room after the last token belongs to an editing field scrolled to its row's
    /// end; otherwise the row ends at the token's slot. A host-set Latin paragraph under right
    /// to left keeps none.
    func testTheRoomAfterTheContent() {
        typealias Field = ZTronSearchField<CatalogSchema>
        let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: 18, contentSize: .large)
        XCTAssertEqual(Field.roomAfterContent(metrics, hasText: false, hasTokens: true, scrollsToEnd: true, mixedParagraph: false), 2, accuracy: 0.001)
        XCTAssertEqual(Field.roomAfterContent(metrics, hasText: false, hasTokens: true, scrollsToEnd: false, mixedParagraph: false), 4.0 / 3, accuracy: 0.001)
        XCTAssertEqual(Field.roomAfterContent(metrics, hasText: true, hasTokens: true, scrollsToEnd: true, mixedParagraph: false), metrics.caretRoomAfterText)
        XCTAssertEqual(Field.roomAfterContent(metrics, hasText: true, hasTokens: true, scrollsToEnd: true, mixedParagraph: true), 0)
        XCTAssertEqual(Field.roomAfterContent(metrics, hasText: false, hasTokens: false, scrollsToEnd: true, mixedParagraph: false), 0)
        // The slot is the content's own; the rest is room.
        XCTAssertEqual(Field.slotAfterContent(metrics, hasText: false, hasTokens: true, mixedParagraph: false), 4.0 / 3, accuracy: 0.001)
        XCTAssertEqual(Field.slotAfterContent(metrics, hasText: true, hasTokens: true, mixedParagraph: false), 0)
        XCTAssertEqual(Field.slotAfterContent(metrics, hasText: false, hasTokens: true, mixedParagraph: true), 0)
        XCTAssertEqual(Field.slotAfterContent(metrics, hasText: false, hasTokens: false, mixedParagraph: false), 0)
    }

    /// The editing field's content is a whole number of points wide, rounded up, and a row that
    /// scrolls to its end keeps what is left of the last point after its content (17.5 at 3x,
    /// the `cancel` and `token-overflow` rows of 2026-12-23).
    func testAScrolledRowIsAWholeNumberOfPointsWide() {
        // A token and "map" at AX5 beside the Cancel button: 260.67 pt in 237.67.
        XCTAssertEqual(ZTronRowWidth.endRoom(contentWidth: 260 + 2.0 / 3, areaWidth: 237 + 2.0 / 3, scrollsToEnd: true, restingRoom: 2.0 / 3), 1.0 / 3, accuracy: 0.0001)
        // Twelve tokens at L: 981.33 pt in 311.
        XCTAssertEqual(ZTronRowWidth.endRoom(contentWidth: 981 + 1.0 / 3, areaWidth: 311, scrollsToEnd: true, restingRoom: 0), 2.0 / 3, accuracy: 0.0001)
        // A whole number of points keeps none; layout's noise does not make it a point more.
        XCTAssertEqual(ZTronRowWidth.endRoom(contentWidth: 1235, areaWidth: 296, scrollsToEnd: true, restingRoom: 0.5), 0, accuracy: 0.0001)
        XCTAssertEqual(ZTronRowWidth.endRoom(contentWidth: 1235.0000001, areaWidth: 296, scrollsToEnd: true, restingRoom: 0.5), 0, accuracy: 0.0001)
        XCTAssertEqual(ZTronRowWidth.endRoom(contentWidth: 1234.9999999, areaWidth: 296, scrollsToEnd: true, restingRoom: 0.5), 0, accuracy: 0.0001)
        // A row that fits, or does not scroll to its end, keeps the room it is given.
        XCTAssertEqual(ZTronRowWidth.endRoom(contentWidth: 109, areaWidth: 247, scrollsToEnd: true, restingRoom: 2.0 / 3), 2.0 / 3)
        XCTAssertEqual(ZTronRowWidth.endRoom(contentWidth: 981 + 1.0 / 3, areaWidth: 311, scrollsToEnd: false, restingRoom: 0), 0)
        // The whole-point width decides whether the row scrolls.
        XCTAssertEqual(ZTronRowWidth.endRoom(contentWidth: 237.5, areaWidth: 237 + 2.0 / 3, scrollsToEnd: true, restingRoom: 0), 0.5, accuracy: 0.0001)
        XCTAssertEqual(ZTronRowWidth.wholePoints(260 + 2.0 / 3), 261)
        XCTAssertEqual(ZTronRowWidth.wholePoints(261), 261)
    }

    /// A row of tokens alone that ends on a whole point: UIKit rounds up a sum in floating
    /// point, slot after slot in the order of the text, and at 3x that sum lands above the
    /// whole point in some rows, which are then a point wider (17.5 and 18.6 at 3x, the
    /// dumps and the row probe of 2026-12-24: the editor's content of each row below).
    func testAWholeRowOfTokensIsAPointWiderWhereItsSumLandsAboveIt() {
        // The twelve tokens of `token-overflow`, in pixels at 3x.
        let large = [214, 122, 213, 184, 357, 220, 291, 183, 288, 225, 298, 241]
        let large18RightToLeft = [214, 122, 213, 184, 371, 220, 291, 183, 288, 225, 298, 241]
        let medium = [205, 117, 204, 177, 341, 211, 279, 175, 276, 215, 285, 230]
        let extraExtraLarge = [252, 141, 249, 217, 423, 258, 344, 214, 341, 265, 352, 283]
        let accessibility1 = [322, 178, 316, 281, 471, 329, 444, 274, 440, 340, 454, 363]
        func editor(_ tokens: [Int], scale: Int = 3) -> CGFloat {
            // The width as the row's views give it, with layout's noise left out.
            let width = CGFloat(tokens.reduce(0, +) + 3 * scale * tokens.count) / CGFloat(scale)
            let summed = ZTronRowWidth.summedSlots(tokenPixels: tokens, scale: CGFloat(scale), spacing: 3)
            return ZTronRowWidth.wholePoints(width, summed: summed)
        }
        // 17.5 at L, runs of the twelve: the first token, how many, the editor's content.
        let runs: [(Int, Int, CGFloat)] = [
            (0, 12, 982), (0, 11, 899), (1, 11, 907), (2, 9, 781), (3, 8, 707), (4, 8, 725), (5, 7, 603),
        ]
        for (start, count, content) in runs {
            XCTAssertEqual(editor(Array(large[start..<(start + count)])), content, "\(count) tokens from \(start)")
        }
        // 18.6 at L right to left, where "Calculators" is 14 px wider: 986.00 pt in 987, and
        // every other whole run of the twelve there.
        XCTAssertEqual(editor(large18RightToLeft), 987)
        let runs18: [(Int, Int, CGFloat)] = [
            (0, 5, 384), (1, 5, 385), (1, 6, 485), (1, 7, 549), (1, 8, 648), (1, 9, 726), (2, 10, 868), (3, 9, 794), (4, 5, 466),
            (4, 6, 544), (5, 7, 603),
        ]
        for (start, count, content) in runs18 {
            XCTAssertEqual(editor(Array(large18RightToLeft[start..<(start + count)])), content, "18.6: \(count) tokens from \(start)")
        }
        // 17.5 at M, XXL and AX1, both directions: whole, and left alone.
        XCTAssertEqual(editor(medium), 941)
        XCTAssertEqual(editor(extraExtraLarge), 1149)
        XCTAssertEqual(editor(accessibility1), 1440)
        // 17.5 at XXL, probed after the rule was built: the two rows it makes a point wider.
        XCTAssertEqual(editor(Array(extraExtraLarge[2...])), 1013)
        XCTAssertEqual(editor(Array(extraExtraLarge[3...])), 927)
        // At 2x a half is a binary fraction: the sum is exact and a whole row is left alone.
        XCTAssertEqual(editor([143, 81, 142, 122], scale: 2), 256)
        XCTAssertEqual(editor(large, scale: 2), 1454)
        // The row's end takes the point, whatever noise the views' own sum carries.
        let summed = ZTronRowWidth.summedSlots(tokenPixels: large18RightToLeft, scale: 3, spacing: 3)
        for width in [986, 986.0000001, 985.9999999] as [CGFloat] {
            XCTAssertEqual(
                ZTronRowWidth.endRoom(contentWidth: width, areaWidth: 311, scrollsToEnd: true, restingRoom: 0, summedSlots: summed), 1,
                accuracy: 0.0001
            )
        }
        // A row with text has no such sum, and a width that is not whole does not ask for it.
        XCTAssertEqual(ZTronRowWidth.endRoom(contentWidth: 986, areaWidth: 311, scrollsToEnd: true, restingRoom: 0), 0, accuracy: 0.0001)
        XCTAssertEqual(ZTronRowWidth.wholePoints(981 + 1.0 / 3, summed: 981.3333333333334), 982)
    }

    /// The sampled caret rooms are the whole-point rule's for the content they were sampled
    /// with, twelve tokens and then an "x", at every entry of every table: the room after the
    /// last token says how far past a whole point the tokens end, and the rule gives the room
    /// after the text from that. It is what lets the rule stand in for the tables on majors
    /// where no other content was measured.
    func testTheSampledCaretRoomsFollowTheWholePointRule() throws {
        typealias Field = ZTronSearchField<CatalogSchema>
        for (major, scale) in [(17, 3), (17, 2), (18, 3), (26, 3), (27, 3)] {
            for size in ZTronSearchFieldMetrics.ContentSize.allCases {
                let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: size, displayScale: CGFloat(scale))
                let advance = try XCTUnwrap(ZTronTextAdvance.width(of: "x", size: metrics.fontSize, weight: metrics.fontWeight))
                func pixels(_ length: CGFloat) -> Int { Int((length * CGFloat(scale)).rounded()) }
                let slot = pixels(Field.slotAfterContent(metrics, hasText: false, hasTokens: true, mixedParagraph: false))
                let beyondSlot = pixels(metrics.caretRoomAfterToken) - slot
                XCTAssertTrue((0..<scale).contains(beyondSlot), "iOS \(major) at \(scale)x, \(size)")
                // The tokens' content, in pixels past a whole point; then the text in place of the slot.
                let tokens = (scale - beyondSlot) % scale
                let text = tokens - slot + pixels(metrics.tokenTextSpacing) + Int((advance * CGFloat(scale) - 0.000001).rounded(.up))
                let room = ZTronRowWidth.endRoom(
                    contentWidth: 1000 + CGFloat(text) / CGFloat(scale), areaWidth: 300, scrollsToEnd: true, restingRoom: -1
                )
                XCTAssertEqual(room, metrics.caretRoomAfterText, accuracy: 0.001, "iOS \(major) at \(scale)x, \(size)")
            }
        }
    }

    /// A token's touch target is its slot: the token and the margins around it, which meet
    /// the neighbouring slots. The margins are the ones the row lays out (17.5 at L and AX5,
    /// the touch maps of 2026-12-23).
    func testATokensSlotTakesTheMarginsAroundIt() {
        typealias Field = ZTronSearchField<CatalogSchema>
        let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: 17, contentSize: .large)
        func slot(_ index: Int, of count: Int, text: Bool, row: LayoutDirection, interface: LayoutDirection) -> (left: CGFloat, right: CGFloat) {
            Field.tokenSlotInsets(metrics, index: index, count: count, hasText: text, rowDirection: row, interfaceDirection: interface)
        }
        func check(_ slot: (left: CGFloat, right: CGFloat), _ left: CGFloat, _ right: CGFloat, line: UInt = #line) {
            XCTAssertEqual(slot.left, left, accuracy: 0.001, line: line)
            XCTAssertEqual(slot.right, right, accuracy: 0.001, line: line)
        }
        // Left to right: 1.67 pt on the left, 1.33 on the right; 2.67 where text follows.
        check(slot(0, of: 2, text: false, row: .leftToRight, interface: .leftToRight), 5.0 / 3, 4.0 / 3)
        check(slot(1, of: 2, text: false, row: .leftToRight, interface: .leftToRight), 5.0 / 3, 4.0 / 3)
        check(slot(0, of: 1, text: true, row: .leftToRight, interface: .leftToRight), 5.0 / 3, 8.0 / 3)
        check(slot(0, of: 2, text: true, row: .leftToRight, interface: .leftToRight), 5.0 / 3, 4.0 / 3)
        // Right to left the margins keep their sides: the first token is the rightmost.
        check(slot(0, of: 2, text: false, row: .rightToLeft, interface: .rightToLeft), 5.0 / 3, 4.0 / 3)
        check(slot(1, of: 2, text: false, row: .rightToLeft, interface: .rightToLeft), 5.0 / 3, 4.0 / 3)
        check(slot(1, of: 2, text: true, row: .rightToLeft, interface: .rightToLeft), 3, 4.0 / 3)
        // Host-set Latin under right to left: 3.00 pt before the token, 1.33 pt after it.
        check(slot(0, of: 1, text: true, row: .leftToRight, interface: .rightToLeft), 3, 4.0 / 3)
        // 27.0 has the same slots (its layout views in four states; a touch anywhere in one selects).
        let glass = ZTronSearchFieldMetrics.metrics(forMajorVersion: 27, contentSize: .large)
        func glassSlot(_ index: Int, of count: Int, text: Bool, row: LayoutDirection, interface: LayoutDirection) -> (left: CGFloat, right: CGFloat) {
            Field.tokenSlotInsets(glass, index: index, count: count, hasText: text, rowDirection: row, interfaceDirection: interface)
        }
        XCTAssertTrue(glass.tokenTouchSelectsAnywhere)
        check(glassSlot(0, of: 2, text: false, row: .leftToRight, interface: .leftToRight), 5.0 / 3, 4.0 / 3)
        check(glassSlot(1, of: 2, text: false, row: .leftToRight, interface: .leftToRight), 5.0 / 3, 4.0 / 3)
        check(glassSlot(0, of: 1, text: true, row: .leftToRight, interface: .leftToRight), 5.0 / 3, 8.0 / 3)
        check(glassSlot(0, of: 2, text: false, row: .rightToLeft, interface: .rightToLeft), 5.0 / 3, 4.0 / 3)
        check(glassSlot(1, of: 2, text: false, row: .rightToLeft, interface: .rightToLeft), 5.0 / 3, 4.0 / 3)
        check(glassSlot(0, of: 1, text: true, row: .leftToRight, interface: .rightToLeft), 3, 4.0 / 3)
        // Neighbouring slots share the space between two tokens, whatever the direction.
        for (row, interface) in [(LayoutDirection.leftToRight, LayoutDirection.leftToRight), (.rightToLeft, .rightToLeft)] {
            let first = slot(0, of: 3, text: true, row: row, interface: interface)
            let second = slot(1, of: 3, text: true, row: row, interface: interface)
            let between = row == .leftToRight ? first.right + second.left : second.right + first.left
            XCTAssertEqual(between, metrics.tokenSpacing, accuracy: 0.001)
        }
    }

    /// UIKit's own hit test on 17.5 (iPhone 15, a field from 8 to 385 pt, sampled every 0.25
    /// pt; section 14.6 of the parity host's MEASUREMENTS.md, cause 15), in the field's
    /// coordinates. Left to right at L the clear button (359.67 to 379.33 pt) is found from
    /// 337.00 pt over the field's whole height, at rest and editing; at AX5 (330.67 to 380.00
    /// pt, 118.67 to 168.00 down a field from 93 pt) from 318.25 pt along the middle and from
    /// 337.00 along the top and bottom.
    func testTheClearButtonTakesTouchesAroundItAndOnTheStripAtTheRightEnd() {
        typealias Field = ZTronSearchField<CatalogSchema>
        let large = CGSize(width: 377, height: 36)
        let largeButton = CGRect(x: 351 + 2.0 / 3, y: 8 + 2.0 / 3, width: 19 + 2.0 / 3, height: 19)
        let largeText = CGRect(x: 31 + 1.0 / 3, y: 2, width: 311, height: 32)
        for editing in [false, true] {
            let region = Field.clearTouchRegion(
                field: large, button: largeButton, textRect: largeText, isEditing: editing, interfaceDirection: .leftToRight
            )
            XCTAssertTrue(region.swallows.isEmpty)
            for y in [2, 18, 34] as [CGFloat] {
                XCTAssertFalse(region.clears(at: CGPoint(x: 328.75, y: y)), "\(y), editing \(editing)")
                XCTAssertTrue(region.clears(at: CGPoint(x: 329, y: y)), "\(y), editing \(editing)")
                XCTAssertTrue(region.clears(at: CGPoint(x: 376.75, y: y)), "\(y), editing \(editing)")
            }
            // Down the button's middle: the whole height.
            XCTAssertTrue(region.clears(at: CGPoint(x: 361.5, y: 0)))
            XCTAssertTrue(region.clears(at: CGPoint(x: 361.5, y: 35.75)))
            XCTAssertFalse(region.clears(at: CGPoint(x: 361.5, y: 36)))
            XCTAssertFalse(region.clears(at: CGPoint(x: 377, y: 18)))
        }

        let largest = CGSize(width: 377, height: 101 + 1.0 / 3)
        let largestButton = CGRect(x: 322 + 2.0 / 3, y: 25 + 2.0 / 3, width: 49 + 1.0 / 3, height: 49 + 1.0 / 3)
        let largestText = CGRect(x: 11, y: 2, width: 301 + 2.0 / 3, height: 97 + 1.0 / 3)
        let atRest = Field.clearTouchRegion(
            field: largest, button: largestButton, textRect: largestText, isEditing: false, interfaceDirection: .leftToRight
        )
        XCTAssertFalse(atRest.clears(at: CGPoint(x: 310, y: 50.67)))
        XCTAssertTrue(atRest.clears(at: CGPoint(x: 310.25, y: 50.67)))
        for y in [2, 99.33] as [CGFloat] {
            XCTAssertFalse(atRest.clears(at: CGPoint(x: 328.75, y: y)), "\(y)")
            XCTAssertTrue(atRest.clears(at: CGPoint(x: 329, y: y)), "\(y)")
        }
    }

    /// The same under right to left. At L the button (13.33 to 33.00 pt) is found from the
    /// field's left edge to 45.25 pt at rest; while the field is editing, to 42.50 pt along the
    /// top and the middle, where the text rectangle (42.67 to 353.67 pt, 95 to 127 pt down) is
    /// in front of it, and to 45.25 along the bottom, below that rectangle. From 353.75 pt to
    /// the field's right edge the button is found too, and a touch there does nothing (the
    /// edge map of `tap-select` and of `clear`: ten touches from 356 to 383 pt). At AX5 the
    /// button (13.33 to 62.67 pt, 118.67 to 168.00 down) is found from 106.25 to 180.50 pt
    /// down its middle and from 374.00 pt on the right.
    func testTheClearButtonsRegionUnderRightToLeft() {
        typealias Field = ZTronSearchField<CatalogSchema>
        let large = CGSize(width: 377, height: 36)
        let button = CGRect(x: 5 + 1.0 / 3, y: 8 + 2.0 / 3, width: 19 + 2.0 / 3, height: 19)
        let text = CGRect(x: 34 + 2.0 / 3, y: 2, width: 311, height: 32)
        let atRest = Field.clearTouchRegion(field: large, button: button, textRect: text, isEditing: false, interfaceDirection: .rightToLeft)
        let editing = Field.clearTouchRegion(field: large, button: button, textRect: text, isEditing: true, interfaceDirection: .rightToLeft)
        for y in [2, 18, 34] as [CGFloat] {
            XCTAssertTrue(atRest.clears(at: CGPoint(x: 0, y: y)), "\(y)")
            XCTAssertTrue(atRest.clears(at: CGPoint(x: 37.25, y: y)), "\(y)")
            // 37.50 pt is the edge itself (25 + 12.5), within rounding of both sides.
            XCTAssertFalse(atRest.clears(at: CGPoint(x: 37.75, y: y)), "\(y)")
        }
        for y in [2, 18] as [CGFloat] {
            XCTAssertTrue(editing.clears(at: CGPoint(x: 34.5, y: y)), "\(y)")
            XCTAssertFalse(editing.clears(at: CGPoint(x: 34.75, y: y)), "\(y)")
        }
        XCTAssertTrue(editing.clears(at: CGPoint(x: 37.25, y: 34)))
        XCTAssertFalse(editing.clears(at: CGPoint(x: 37.75, y: 34)))
        for region in [atRest, editing] {
            for y in [2, 18, 34] as [CGFloat] {
                XCTAssertFalse(region.swallows(at: CGPoint(x: 345.5, y: y)), "\(y)")
                XCTAssertTrue(region.swallows(at: CGPoint(x: 345.75, y: y)), "\(y)")
                XCTAssertTrue(region.swallows(at: CGPoint(x: 376.75, y: y)), "\(y)")
                XCTAssertFalse(region.clears(at: CGPoint(x: 360, y: y)), "\(y)")
            }
        }

        let largest = CGSize(width: 377, height: 101 + 1.0 / 3)
        let largestButton = CGRect(x: 5 + 1.0 / 3, y: 25 + 2.0 / 3, width: 49 + 1.0 / 3, height: 49 + 1.0 / 3)
        let largestText = CGRect(x: 64 + 1.0 / 3, y: 2, width: 301 + 2.0 / 3, height: 97 + 1.0 / 3)
        let largestAtRest = Field.clearTouchRegion(
            field: largest, button: largestButton, textRect: largestText, isEditing: false, interfaceDirection: .rightToLeft
        )
        XCTAssertFalse(largestAtRest.clears(at: CGPoint(x: 30, y: 13)))
        XCTAssertTrue(largestAtRest.clears(at: CGPoint(x: 30, y: 13.25)))
        XCTAssertTrue(largestAtRest.clears(at: CGPoint(x: 30, y: 87.25)))
        XCTAssertFalse(largestAtRest.clears(at: CGPoint(x: 30, y: 87.75)))
        XCTAssertFalse(largestAtRest.swallows(at: CGPoint(x: 365.75, y: 2)))
        XCTAssertTrue(largestAtRest.swallows(at: CGPoint(x: 366, y: 2)))
        // With a Cancel button (a field from 49 to 385 pt, the button from 54.33 pt): the text
        // rectangle from 113.33 pt is in front while editing, 2.83 pt before the region's end.
        let narrow = CGSize(width: 336, height: 101 + 1.0 / 3)
        let narrowText = CGRect(x: 64 + 1.0 / 3, y: 2, width: 260 + 2.0 / 3, height: 97 + 1.0 / 3)
        let narrowEditing = Field.clearTouchRegion(
            field: narrow, button: largestButton, textRect: narrowText, isEditing: true, interfaceDirection: .rightToLeft
        )
        XCTAssertTrue(narrowEditing.clears(at: CGPoint(x: 64.25, y: 50.67)))
        XCTAssertFalse(narrowEditing.clears(at: CGPoint(x: 64.5, y: 50.67)))
        XCTAssertTrue(narrowEditing.swallows(at: CGPoint(x: 325, y: 2)))
        XCTAssertFalse(narrowEditing.swallows(at: CGPoint(x: 324.75, y: 2)))
    }

    /// The strip at the right end under left to right, from UIKit's hit test on 17.5: found
    /// from 337.00 pt in a field from 8 to 385 pt and from 319.00 pt in the iPhone SE's (8 to
    /// 367 pt), 48 pt; beside a Cancel button from 274.25 pt and not at 274.00 in a field that
    /// ends at 321 pt, and from 258.75 pt and not at 258.50 in the SE's, which ends at 303 pt.
    func testTheClearButtonsStripIsAShareOfANarrowField() {
        typealias Field = ZTronSearchField<CatalogSchema>
        XCTAssertEqual(Field.clearTouchStripWidth(fieldWidth: 377), 48)
        XCTAssertEqual(Field.clearTouchStripWidth(fieldWidth: 359), 48)
        XCTAssertEqual(Field.clearTouchStripWidth(fieldWidth: 804), 48)
        for (width, outside, inside) in [(313, 266.0, 266.25), (295, 250.5, 250.75)] as [(CGFloat, CGFloat, CGFloat)] {
            let left = width - Field.clearTouchStripWidth(fieldWidth: width)
            XCTAssertGreaterThan(left, outside, "\(width)")
            XCTAssertLessThanOrEqual(left, inside, "\(width)")
            // The field at L with "map" typed: the text rectangle is in front of the room
            // around the button, the strip in front of the text rectangle.
            let region = Field.clearTouchRegion(
                field: CGSize(width: width, height: 36),
                button: CGRect(x: width - 25 - 1.0 / 3, y: 8 + 2.0 / 3, width: 19 + 2.0 / 3, height: 19),
                textRect: CGRect(x: 31 + 1.0 / 3, y: 2, width: width - 66, height: 32),
                isEditing: true, interfaceDirection: .leftToRight
            )
            for y in [2, 18, 34] as [CGFloat] {
                XCTAssertFalse(region.clears(at: CGPoint(x: outside, y: y)), "\(width), \(y)")
                XCTAssertTrue(region.clears(at: CGPoint(x: inside, y: y)), "\(width), \(y)")
            }
        }
    }

    /// 17.5, the iPhone 15 at L, `token-overflow` at rest, left to right (a field from 8 to 385
    /// pt and 93 to 129 pt; the text area to 350.33 pt; "Calculators", the fifth token, from
    /// 297.33 to 416.33 pt). One touch at each place of the clear map: the reference selected
    /// the token at 319.67 pt, did nothing from 325.67 to 349.67 pt, cleared from 351.67 to
    /// 383.33 pt and over the field's whole height, and only began editing outside the field.
    func testATouchGoesByWhereItLanded() {
        typealias Field = ZTronSearchField<CatalogSchema>
        let field = CGSize(width: 377, height: 36)
        let area = CGRect(x: 31 + 1.0 / 3, y: 0, width: 311, height: 36)
        let button = CGRect(x: 351 + 2.0 / 3, y: 8 + 2.0 / 3, width: 19 + 2.0 / 3, height: 19)
        let text = CGRect(x: 31 + 1.0 / 3, y: 2, width: 311, height: 32)
        let region = Field.clearTouchRegion(field: field, button: button, textRect: text, isEditing: false, interfaceDirection: .leftToRight)
        let cut = UUID(), whole = UUID()
        let slots = [
            whole: CGRect(x: 225, y: 6, width: 64 + 1.0 / 3, height: 24 + 1.0 / 3),
            cut: CGRect(x: 289 + 1.0 / 3, y: 6, width: 119, height: 24 + 1.0 / 3),
        ]
        func target(
            _ x: CGFloat, _ y: CGFloat = 18 + 1.0 / 6, anywhere: Bool = false, row: LayoutDirection = .leftToRight,
            region: ZTronClearTouchRegion? = region
        ) -> ZTronTouchTarget {
            // The map's places are the stage's: the field starts at 8 and 93 pt.
            Field.touchTarget(
                at: CGPoint(x: x - 8, y: y), field: field, area: area, slots: slots, selectsAnywhere: anywhere,
                rowDirection: row, isEditing: false, clearRegion: region
            )
        }
        // The halves of what the area shows of the token, 297.33 to 350.33 pt: they meet at 323.83.
        XCTAssertEqual(target(319.67), .token(cut))
        XCTAssertEqual(target(323.5), .token(cut))
        XCTAssertEqual(target(324), .nothing)
        XCTAssertEqual(target(325.67), .nothing)
        XCTAssertEqual(target(349.67), .nothing)
        // Past the area's edge the token is not shown: the clear button's region.
        XCTAssertEqual(target(351.67), .clear)
        XCTAssertEqual(target(383.33), .clear)
        XCTAssertEqual(target(369.5, 0.67), .clear)
        XCTAssertEqual(target(369.5, 35.67), .clear)
        // Beside the field.
        XCTAssertEqual(target(385.33), .beside)
        XCTAssertEqual(target(369.5, -1.33), .beside)
        XCTAssertEqual(target(369.5, 37.67), .beside)
        XCTAssertEqual(target(7.5), .beside)
        // A token the area shows whole: its own halves. Above a token, the field.
        XCTAssertEqual(target(240), .token(whole))
        XCTAssertEqual(target(290), .nothing)
        XCTAssertEqual(target(240, 3), .field)
        XCTAssertEqual(target(20), .field)
        // The halves follow the row's paragraph; from iOS 26 the whole slot selects.
        XCTAssertEqual(target(240, row: .rightToLeft), .nothing)
        XCTAssertEqual(target(290, row: .rightToLeft), .token(whole))
        XCTAssertEqual(target(325.67, row: .rightToLeft), .token(cut))
        XCTAssertEqual(target(319.67, row: .rightToLeft), .nothing)
        XCTAssertEqual(target(325.67, anywhere: true), .token(cut))
        XCTAssertEqual(target(290, anywhere: true), .token(whole))
        // No clear button: the field's own.
        XCTAssertEqual(target(369.5, region: nil), .field)
        XCTAssertEqual(target(351.67, region: nil), .field)
        // Under a right-to-left interface the strip at the right end takes the touch and drops it.
        let mirrored = Field.clearTouchRegion(
            field: field, button: CGRect(x: 5 + 1.0 / 3, y: 8 + 2.0 / 3, width: 19 + 2.0 / 3, height: 19),
            textRect: CGRect(x: 34 + 2.0 / 3, y: 2, width: 311, height: 32), isEditing: false, interfaceDirection: .rightToLeft
        )
        XCTAssertEqual(target(369.5, region: mirrored), .nothing)
        XCTAssertEqual(target(23.17, region: mirrored), .clear)
        // The row's last token there (17.5 at L, `token-overflow` at rest: the chip from 44.33 pt,
        // its slot from the area's edge at 42.67): the clear button's region up to the slot, and
        // the slot's far half from its first point, where the reference does nothing.
        let last = UUID()
        func mirroredTarget(_ x: CGFloat) -> ZTronTouchTarget {
            Field.touchTarget(
                at: CGPoint(x: x - 8, y: 18 + 1.0 / 6), field: field, area: CGRect(x: 34 + 2.0 / 3, y: 0, width: 311, height: 36),
                slots: [last: CGRect(x: 34 + 2.0 / 3, y: 6, width: 83 + 1.0 / 3, height: 24 + 1.0 / 3)], selectsAnywhere: false,
                rowDirection: .rightToLeft, isEditing: false, clearRegion: mirrored
            )
        }
        XCTAssertEqual(mirroredTarget(41), .clear)
        XCTAssertEqual(mirroredTarget(43), .nothing)
        XCTAssertEqual(mirroredTarget(57), .nothing)
        XCTAssertEqual(mirroredTarget(100), .token(last))
    }

    /// The same field while it is editing, the row scrolled to its end: "Outbreak", the ninth
    /// token, from -11.33 to 84.67 pt, the text area from 39.33 pt. The edge map's touches at
    /// 10 to 34 pt, in the field's padding, selected the token; those at 37 to 73 pt did
    /// nothing. The halves are the whole token's, and they meet at 36.67 pt.
    func testWhileEditingATokensHalvesAreTheWholeTokens() {
        typealias Field = ZTronSearchField<CatalogSchema>
        let field = CGSize(width: 377, height: 36)
        let area = CGRect(x: 31 + 1.0 / 3, y: 0, width: 311, height: 36)
        let button = CGRect(x: 351 + 2.0 / 3, y: 8 + 2.0 / 3, width: 19 + 2.0 / 3, height: 19)
        let text = CGRect(x: 31 + 1.0 / 3, y: 2, width: 311, height: 32)
        let cut = UUID(), next = UUID()
        let slots = [
            cut: CGRect(x: -19 - 1.0 / 3, y: 6, width: 96, height: 24 + 1.0 / 3),
            next: CGRect(x: 79 + 2.0 / 3, y: 6, width: 75, height: 24 + 1.0 / 3),
        ]
        func target(_ x: CGFloat, _ y: CGFloat = 18, editing: Bool = true, anywhere: Bool = false) -> ZTronTouchTarget {
            Field.touchTarget(
                at: CGPoint(x: x - 8, y: y), field: field, area: area, slots: slots, selectsAnywhere: anywhere,
                rowDirection: .leftToRight, isEditing: editing,
                clearRegion: Field.clearTouchRegion(
                    field: field, button: button, textRect: text, isEditing: editing, interfaceDirection: .leftToRight
                )
            )
        }
        for x in stride(from: 10, through: 34, by: 3) as StrideThrough<CGFloat> { XCTAssertEqual(target(x), .token(cut), "\(x)") }
        for x in stride(from: 37, through: 73, by: 3) as StrideThrough<CGFloat> { XCTAssertEqual(target(x), .nothing, "\(x)") }
        XCTAssertEqual(target(90), .token(next))
        XCTAssertEqual(target(130), .nothing)
        // Above the token the padding is the field's.
        XCTAssertEqual(target(20, 3), .field)
        // At rest the same places would go by what is shown, and the padding is the field's.
        XCTAssertEqual(target(20, editing: false), .field)
        XCTAssertEqual(target(43, editing: false), .token(cut))
        XCTAssertEqual(target(70, editing: false), .nothing)
        // From iOS 26 the hidden part was not measured: the field's.
        XCTAssertEqual(target(20, anywhere: true), .field)
        XCTAssertEqual(target(70, anywhere: true), .token(cut))
    }

    /// A slot's touch target is the part of it inside the text area.
    func testOnlyTheShownPartOfASlotTakesTouches() {
        typealias Field = ZTronSearchField<CatalogSchema>
        let whole = CGRect(x: 10, y: 5, width: 40, height: 22)
        XCTAssertEqual(Field.shownPart(of: whole, areaWidth: 311), CGRect(x: 0, y: 0, width: 40, height: 22))
        // Cut by the area's left edge and by its right one.
        XCTAssertEqual(Field.shownPart(of: whole.offsetBy(dx: -25, dy: 0), areaWidth: 311), CGRect(x: 15, y: 0, width: 25, height: 22))
        XCTAssertEqual(Field.shownPart(of: whole.offsetBy(dx: 290, dy: 0), areaWidth: 311), CGRect(x: 0, y: 0, width: 11, height: 22))
        // Scrolled out on either side.
        XCTAssertNil(Field.shownPart(of: whole.offsetBy(dx: -50, dy: 0), areaWidth: 311))
        XCTAssertNil(Field.shownPart(of: whole.offsetBy(dx: 301, dy: 0), areaWidth: 311))
        XCTAssertNil(Field.shownPart(of: whole.offsetBy(dx: 900, dy: 0), areaWidth: 311))
    }

    /// 27.0 at L under right to left (a field from 8 to 385 pt and 93 to 137 pt, the button
    /// from 22.33 to 42.33 pt, the text rectangle from 52.00 to 345.33 pt): UIKit's hit test
    /// finds the button from 10.00 to 54.75 pt at rest, to 51.75 pt along the top and the
    /// middle while editing, and from 337.00 pt on the right, the strip of a left-to-right
    /// interface.
    func testFromIOS26TheStripIsTheSameInBothDirections() {
        typealias Field = ZTronSearchField<CatalogSchema>
        let field = CGSize(width: 377, height: 44)
        let button = CGRect(x: 14 + 1.0 / 3, y: 11 + 2.0 / 3, width: 20, height: 20)
        let text = CGRect(x: 44, y: 2, width: 293 + 1.0 / 3, height: 40)
        func region(editing: Bool) -> ZTronClearTouchRegion {
            Field.clearTouchRegion(
                field: field, button: button, textRect: text, isEditing: editing, interfaceDirection: .rightToLeft,
                stripSameInBothDirections: true
            )
        }
        for editing in [false, true] {
            for y in [2, 22, 42] as [CGFloat] {
                XCTAssertFalse(region(editing: editing).swallows(at: CGPoint(x: 328.75, y: y)), "\(y)")
                XCTAssertTrue(region(editing: editing).swallows(at: CGPoint(x: 329, y: y)), "\(y)")
                XCTAssertFalse(region(editing: editing).clears(at: CGPoint(x: 340, y: y)), "\(y)")
                XCTAssertFalse(region(editing: editing).clears(at: CGPoint(x: 1.75, y: y)), "\(y)")
                XCTAssertTrue(region(editing: editing).clears(at: CGPoint(x: 2, y: y)), "\(y)")
            }
        }
        XCTAssertTrue(region(editing: false).clears(at: CGPoint(x: 46.75, y: 22)))
        XCTAssertFalse(region(editing: false).clears(at: CGPoint(x: 47, y: 22)))
        XCTAssertTrue(region(editing: true).clears(at: CGPoint(x: 43.75, y: 22)))
        XCTAssertFalse(region(editing: true).clears(at: CGPoint(x: 44, y: 22)))
        XCTAssertTrue(region(editing: true).clears(at: CGPoint(x: 46.75, y: 42)))
        // The same field on iOS 17 and 18: the strip from the text rectangle's right edge.
        let before = Field.clearTouchRegion(field: field, button: button, textRect: text, isEditing: false, interfaceDirection: .rightToLeft)
        XCTAssertFalse(before.swallows(at: CGPoint(x: 337, y: 22)))
        XCTAssertTrue(before.swallows(at: CGPoint(x: 337.5, y: 22)))
    }

    func testARectanglesPartsOutsideAnother() {
        let rect = CGRect(x: 0, y: 0, width: 10, height: 10)
        XCTAssertEqual(ZTronClearTouchRegion.parts(of: rect, outside: CGRect(x: 20, y: 0, width: 5, height: 5)), [rect])
        XCTAssertEqual(ZTronClearTouchRegion.parts(of: rect, outside: CGRect(x: -1, y: -1, width: 12, height: 12)), [])
        XCTAssertEqual(
            ZTronClearTouchRegion.parts(of: rect, outside: CGRect(x: 4, y: 2, width: 20, height: 6)),
            [CGRect(x: 0, y: 0, width: 4, height: 10), CGRect(x: 4, y: 0, width: 6, height: 2), CGRect(x: 4, y: 8, width: 6, height: 2)]
        )
        let parts = ZTronClearTouchRegion.parts(of: rect, outside: CGRect(x: 3, y: 3, width: 4, height: 4))
        XCTAssertEqual(parts.count, 4)
        XCTAssertEqual(parts.reduce(0) { $0 + $1.width * $1.height }, 84, accuracy: 0.0001)
    }

    func testTheSampledDesignFlagsPerMajor() {
        for (major, typed, touch, before26) in [(17, false, false, true), (18, true, false, true), (26, false, true, false), (27, false, true, false)] {
            let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: .large)
            XCTAssertEqual(metrics.typedParagraphFollowsKeyboard, typed, "iOS \(major)")
            XCTAssertEqual(metrics.tokenTouchSelectsAnywhere, touch, "iOS \(major)")
            XCTAssertEqual(metrics.caretAfterOppositeRunAtRowStart, before26, "iOS \(major)")
            XCTAssertEqual(metrics.idleRowShowsStart, !before26, "iOS \(major)")
            XCTAssertEqual(metrics.clearStripSameInBothDirections, !before26, "iOS \(major)")
        }
    }

    /// Which end of an overflowing row shows (17.5/18.6 and 27.0 `token-overflow` under right
    /// to left): while editing, the caret's; otherwise the left end before iOS 26, the start
    /// after.
    func testTheShownEndOfAnOverflowingRow() {
        typealias Field = ZTronSearchField<CatalogSchema>
        let m18 = ZTronSearchFieldMetrics.metrics(forMajorVersion: 18, contentSize: .large)
        let m27 = ZTronSearchFieldMetrics.metrics(forMajorVersion: 27, contentSize: .large)
        XCTAssertTrue(Field.caretStandsAtRowStart(m18, interface: .rightToLeft, rowDirection: .rightToLeft, hasTokens: true, text: "x"))
        XCTAssertTrue(Field.caretStandsAtRowStart(m18, interface: .rightToLeft, rowDirection: .rightToLeft, hasTokens: true, text: "map 12"), "digits after Latin")
        XCTAssertFalse(Field.caretStandsAtRowStart(m18, interface: .rightToLeft, rowDirection: .rightToLeft, hasTokens: true, text: "harbor "), "a trailing space")
        XCTAssertFalse(Field.caretStandsAtRowStart(m18, interface: .rightToLeft, rowDirection: .rightToLeft, hasTokens: true, text: "map."), "trailing punctuation")
        XCTAssertFalse(Field.caretStandsAtRowStart(m18, interface: .rightToLeft, rowDirection: .rightToLeft, hasTokens: true, text: "\u{0628}x"), "right-to-left text before the Latin")
        XCTAssertFalse(Field.caretStandsAtRowStart(m18, interface: .rightToLeft, rowDirection: .rightToLeft, hasTokens: true, text: "x\u{0628}"))
        XCTAssertFalse(Field.caretStandsAtRowStart(m18, interface: .rightToLeft, rowDirection: .rightToLeft, hasTokens: true, text: "12"), "no strong character")
        XCTAssertFalse(Field.caretStandsAtRowStart(m18, interface: .rightToLeft, rowDirection: .rightToLeft, hasTokens: false, text: "x"))
        XCTAssertFalse(Field.caretStandsAtRowStart(m18, interface: .leftToRight, rowDirection: .leftToRight, hasTokens: true, text: "x"))
        XCTAssertFalse(Field.caretStandsAtRowStart(m27, interface: .rightToLeft, rowDirection: .rightToLeft, hasTokens: true, text: "x"))
        XCTAssertEqual(Field.shownEdge(m18, isEditing: true, rowDirection: .rightToLeft, caretAtRowStart: true), .right)
        XCTAssertEqual(Field.shownEdge(m18, isEditing: true, rowDirection: .rightToLeft, caretAtRowStart: false), .left)
        XCTAssertEqual(Field.shownEdge(m18, isEditing: true, rowDirection: .leftToRight, caretAtRowStart: false), .right)
        XCTAssertEqual(Field.shownEdge(m18, isEditing: false, rowDirection: .rightToLeft, caretAtRowStart: false), .left)
        XCTAssertEqual(Field.shownEdge(m27, isEditing: false, rowDirection: .rightToLeft, caretAtRowStart: false), .right)
        XCTAssertEqual(Field.shownEdge(m27, isEditing: false, rowDirection: .leftToRight, caretAtRowStart: false), .left)
    }

    /// Only a touch in the area and off the row is on the empty part (a touch above the end
    /// of the text is on the row, and leaves the caret where it is).
    func testTheEmptyPartIsTheAreaOffTheRow() {
        let geometry = ZTronRowGeometry(area: CGRect(x: 40, y: 0, width: 300, height: 36), row: CGRect(x: 200, y: 0, width: 140, height: 36))
        XCTAssertTrue(geometry.holdsEmptyPart(at: CGPoint(x: 100, y: 18)))
        XCTAssertTrue(geometry.holdsEmptyPart(at: CGPoint(x: 100, y: 2)), "the whole height of the area")
        XCTAssertFalse(geometry.holdsEmptyPart(at: CGPoint(x: 250, y: 2)), "above the text: on the row")
        XCTAssertFalse(geometry.holdsEmptyPart(at: CGPoint(x: 20, y: 18)), "the glyph, outside the area")
    }

    // MARK: Selection reports

    /// The reference's delegate hears of every selection change, two in one Cancel among them
    /// (the caret moves, then the field empties); the field reported once per outcome.
    func testEverySelectionReportedIsOneForTheHost() {
        var core = Core(tokens: [token("Maps")])
        _ = core.focusChanged(to: true, policies: textPolicies)
        for character in "map" { _ = core.inputChanged(to: core.buffer + String(character), policies: textPolicies) }
        let cancelled = core.cancel(policies: textPolicies)
        let reported = cancelled.events.filter { if case .didChangeSelection = $0 { return true } else { return false } }
        XCTAssertEqual(reported.count, 2, "\(cancelled.events)")
        XCTAssertEqual(cancelled.reportedSelections.count, reported.count, "one report for the host per event")
        XCTAssertEqual(cancelled.reportedSelections.last, ZTronSearchSelection(textLocation: 0, textLength: 0))
    }

    /// A token the host inserts or removes while the field edits moves the caret in the
    /// reference's document, and the reference reports it (iOS 18 compares text selection).
    func testAHostMadeTokenChangeWhileEditingReportsTheCaretMove() {
        let maps = token("Maps"), tips = token("Tips")
        var core = Core(tokens: [maps])
        _ = core.focusChanged(to: true, policies: textPolicies)
        let inserted = core.adopt(text: "", tokens: [maps, tips], policies: textPolicies, reportsTokenMoves: true)
        XCTAssertEqual(inserted.events, [.didChangeSelection(tokens: [], textLocation: 0, textLength: 0)])
        let removed = core.adopt(text: "", tokens: [tips], policies: textPolicies, reportsTokenMoves: true)
        XCTAssertEqual(removed.events, [.didChangeSelection(tokens: [], textLocation: 0, textLength: 0)])

        // Not editing: adopted in silence, and the next report starts from there.
        var idle = Core(tokens: [maps])
        XCTAssertEqual(idle.adopt(text: "", tokens: [maps, tips], policies: textPolicies, reportsTokenMoves: true), Core.Outcome())
        // Below iOS 18 only token selection is reported, and none moved.
        var tokensOnly = Core(tokens: [maps])
        _ = tokensOnly.focusChanged(to: true, policies: Core.Policies())
        XCTAssertEqual(tokensOnly.adopt(text: "", tokens: [maps, tips], reportsTokenMoves: true).events, [])
    }
}
