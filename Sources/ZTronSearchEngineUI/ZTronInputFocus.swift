import Foundation

/// The end of editing on the major where SwiftUI's focus state of the inner input and UIKit's
/// editing disagree: iOS 17 (`ZTronSearchField.takesEditingFromInput`).
///
/// On iPadOS 17 SwiftUI sets a `TextField`'s focus state false whenever UIKit's keyboard-focus
/// system lets go of the input (its focused item goes from the input to nil, or the system goes
/// away with the hardware keyboard), and true again once the system holds the input long enough
/// (in the 17.5 traces holds of 3 ms or less never brought it back and every hold of 16 ms or more
/// did, 5 to 26 ms after it began; none fell between). UIKit's text field stays first responder and keeps editing throughout; it
/// ends nothing. Under XCUITest's hardware keys the system lets go at every key, so the focus state
/// drops wherever it was held; a keyboard that goes away mid-edit drops it once. iOS 18.6 keeps the
/// focus state through the same updates. The input's editing callback
/// (`TextField(_:text:onEditingChanged:)`) follows UIKit instead: true where UIKit begins
/// editing, false where it ends, silent through the rest. All of this was traced on the 17.5 and
/// 18.6 simulators only.
///
/// So a focus state lost while UIKit is still editing does not end the field's editing: the
/// field goes on editing, as UIKit does, until UIKit reports the end. Begin still comes from the
/// focus state, as on every other major. Setting the focus state true again does not take while
/// UIKit's text field is first responder (traced on 17.5 with the window's focus system gone,
/// between XCUITest's keys and with the keyboard detached). A lost focus state is already false,
/// so setting it false is taken to change nothing (not traced), and a field that gives up focus in
/// that state disables the input until UIKit has ended editing (20 ms after a Cancel tap, in the one trace of it on 17.5).
///
/// A host's `.focused` binding follows the same focus state: while it is lost the binding reads
/// false though the field is editing, and setting it false ends nothing, as before this type. Only
/// the field's own resign (Cancel, a refused begin) goes through `resign(focusState:)`.
struct ZTronInputFocus: Equatable, Sendable {
    enum Step: Equatable, Sendable {
        /// Nothing to do.
        case none
        /// Report the focus change to the field, as it came.
        case report(Bool)
        /// Report the end once UIKit has handled the event it came in: the search key's
        /// `onSubmit` comes after the callback, and decides whether focus comes back.
        case reportEndNextTurn
        /// Set the focus state false.
        case resign
        /// Disable the input until UIKit ends editing: the focus state is already false.
        case disableInput
    }

    /// UIKit's text field is editing, by the callback's last report.
    private(set) var inputEditing = false

    /// SwiftUI's focus state of the input changed.
    /// - Parameter fieldEditing: the field is editing (its core).
    func focusStateChanged(to focused: Bool, fieldEditing: Bool) -> Step {
        // A loss while UIKit still edits waits for UIKit's word (`inputEditingChanged`);
        // a loss UIKit reported first, or one with nothing to end, is the end.
        if !focused, fieldEditing, inputEditing { return .none }
        return .report(focused)
    }

    /// The input's editing callback: UIKit began or ended editing.
    mutating func inputEditingChanged(to editing: Bool, focusState: Bool, fieldEditing: Bool) -> Step {
        inputEditing = editing
        // While the focus state is still held, SwiftUI drops it shortly after UIKit (6 to 22 ms
        // on 17.5) and reports the end itself.
        guard !editing, fieldEditing, !focusState else { return .none }
        return .reportEndNextTurn
    }

    /// Whether an end UIKit reported still stands once the event is handled: UIKit did not
    /// begin again in between, and the field is still editing.
    func endStands(fieldEditing: Bool) -> Bool {
        !inputEditing && fieldEditing
    }

    /// The field gives up focus (Cancel, a refused begin).
    func resign(focusState: Bool) -> Step {
        !focusState && inputEditing ? .disableInput : .resign
    }
}
