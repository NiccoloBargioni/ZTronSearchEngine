import XCTest
import ZTronSearchFixtures
@testable import ZTronSearchEngineUI

/// The iOS 17 end of editing (`ZTronInputFocus`), over the sequences traced on the 17.5 iPad and
/// iPhone simulators, and four no trace shows (a tap elsewhere, a refused begin, UIKit beginning
/// again before a deferred end is handled, a resign with nothing editing): a focus-state loss UIKit
/// agrees with ends editing, a loss it does not ends nothing.
final class InputFocusTests: XCTestCase {
    /// Editing as a tap begins it: UIKit reports first, the focus state follows and begins.
    private func editing() -> ZTronInputFocus {
        var focus = ZTronInputFocus()
        XCTAssertEqual(focus.inputEditingChanged(to: true, focusState: false, fieldEditing: false), .none)
        XCTAssertEqual(focus.focusStateChanged(to: true, fieldEditing: false), .report(true))
        return focus
    }

    func testBeginComesFromTheFocusState() {
        XCTAssertTrue(editing().inputEditing)
    }

    func testAnEndUIKitReportsFirstIsReportedWhenTheFocusStateFollows() {
        var focus = editing()
        // UIKit ends, SwiftUI follows 6 to 22 ms later: traced with the callback at the 17.5
        // iPhone's Cancel; the search key and teardown end in this order by UIKit's own events
        // before the fix; a tap elsewhere is not traced.
        XCTAssertEqual(focus.inputEditingChanged(to: false, focusState: true, fieldEditing: true), .none)
        XCTAssertEqual(focus.focusStateChanged(to: false, fieldEditing: true), .report(false))
    }

    func testAnEndSwiftUIStartsIsReportedWhenUIKitEnds() {
        var focus = editing()
        // A hardware key drops the focus state; the search key or teardown then ends UIKit's
        // editing. The end is reported once the event is handled: the view does it after
        // `onSubmit`, which decides whether focus comes back.
        XCTAssertEqual(focus.focusStateChanged(to: false, fieldEditing: true), .none)
        XCTAssertEqual(focus.inputEditingChanged(to: false, focusState: false, fieldEditing: true), .reportEndNextTurn)
        XCTAssertTrue(focus.endStands(fieldEditing: true))
    }

    func testALossUIKitNeverConfirmsEndsNothing() {
        let focus = editing()
        // A hardware key under XCUITest, or the keyboard going away: the focus system lets go,
        // then holds the input again.
        XCTAssertEqual(focus.focusStateChanged(to: false, fieldEditing: true), .none)
        XCTAssertEqual(focus.focusStateChanged(to: true, fieldEditing: true), .report(true), "the field, still editing, ignores it")
        XCTAssertEqual(focus.focusStateChanged(to: false, fieldEditing: true), .none)
        XCTAssertTrue(focus.inputEditing)
    }

    func testAnEndUIKitTakesBackBeforeTheEventIsHandledDoesNotStand() {
        var focus = editing()
        XCTAssertEqual(focus.focusStateChanged(to: false, fieldEditing: true), .none)
        XCTAssertEqual(focus.inputEditingChanged(to: false, focusState: false, fieldEditing: true), .reportEndNextTurn)
        XCTAssertEqual(focus.inputEditingChanged(to: true, focusState: false, fieldEditing: true), .none)
        XCTAssertFalse(focus.endStands(fieldEditing: true))
        XCTAssertFalse(ZTronInputFocus().endStands(fieldEditing: false), "nothing to end")
    }

    func testResigningAHeldFocusStateSetsItFalse() {
        var focus = editing()
        XCTAssertEqual(focus.resign(focusState: true), .resign)
        // Cancel on the 17.5 iPhone: UIKit ends, then the focus state follows.
        XCTAssertEqual(focus.inputEditingChanged(to: false, focusState: true, fieldEditing: true), .none)
        XCTAssertEqual(focus.focusStateChanged(to: false, fieldEditing: true), .report(false))
    }

    func testResigningALostFocusStateDisablesTheInput() {
        var focus = editing()
        XCTAssertEqual(focus.focusStateChanged(to: false, fieldEditing: true), .none)
        // Cancel: the lost focus state is already false; setting it false is taken not to reach
        // UIKit (not traced).
        XCTAssertEqual(focus.resign(focusState: false), .disableInput)
        XCTAssertEqual(focus.inputEditingChanged(to: false, focusState: false, fieldEditing: true), .reportEndNextTurn)
    }

    func testResigningWhenUIKitIsNotEditingSetsTheFocusStateFalse() {
        XCTAssertEqual(ZTronInputFocus().resign(focusState: false), .resign)
    }

    func testALossWithNothingToEndIsReported() {
        var focus = ZTronInputFocus()
        // A begin the policy refused (not traced: the lab's policy allowed every begin): the field
        // never began, and gives the focus back.
        XCTAssertEqual(focus.inputEditingChanged(to: true, focusState: false, fieldEditing: false), .none)
        XCTAssertEqual(focus.focusStateChanged(to: false, fieldEditing: false), .report(false))
        XCTAssertEqual(focus.inputEditingChanged(to: false, focusState: false, fieldEditing: false), .none)
    }

    func testOnlyIOS17TakesEditingFromTheInput() {
        let expected: Bool
        #if os(iOS)
        if #available(iOS 18.0, *) { expected = false } else if #available(iOS 17.0, *) { expected = true } else { expected = false }
        #else
        expected = false
        #endif
        XCTAssertEqual(ZTronSearchField<CatalogSchema>.takesEditingFromInput, expected)
    }
}
