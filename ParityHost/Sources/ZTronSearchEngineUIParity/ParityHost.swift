import GameController
import UIKit

/// Entry point of the parity host app: builds the stage and, when the environment names a
/// channel directory, starts answering a driver's commands.
@MainActor
public enum ParityHost {
    /// Environment variable: the directory of the command channel (see ``ParityChannel``).
    public static let channelVariable = "ZTRON_PARITY_CHANNEL"

    private static var session: ParitySession?

    public static func makeRootViewController(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> UIViewController {
        let stage = ParityStageController()
        if let path = environment[channelVariable], !path.isEmpty {
            let session = ParitySession(stage: stage, channel: ParityChannel(directory: URL(fileURLWithPath: path)))
            session.start()
            self.session = session
        }
        return stage
    }
}

/// The host's window. It counts the key presses that reach the app, which is how a run proves
/// which input path it exercised: a hardware keyboard delivers `UIPress` events with a key, the
/// on-screen keyboard delivers none.
///
/// It also keeps a short trace of what reached the app, for a driver whose key went nowhere
/// (X22): the touches that ended, the text fields that began or ended editing or changed
/// their text, the on-screen keyboard's notifications, and every key press with the first
/// responder it found and whether the system knew of a hardware keyboard then.
@MainActor
public final class ParityWindow: UIWindow {
    public private(set) static var keyPressCount = 0

    public static func resetKeyPressCount() {
        keyPressCount = 0
    }

    private static var trace: [(time: CFTimeInterval, what: String)] = []
    private static var observers: [NSObjectProtocol] = []

    private static func note(_ what: String) {
        trace.append((CACurrentMediaTime(), what))
        if trace.count > 40 { trace.removeFirst(trace.count - 40) }
    }

    private static func name(_ responder: AnyObject?) -> String {
        guard let responder else { return "nobody" }
        var text = String(describing: type(of: responder))
        if let field = responder as? UITextField { text += field.isEditing ? ", editing" : ", not editing" }
        return text
    }

    private static func observeTextFields() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        for (notification, what) in [
            (UITextField.textDidBeginEditingNotification, "began editing"),
            (UITextField.textDidEndEditingNotification, "ended editing"),
            (UITextField.textDidChangeNotification, "text changed"),
        ] {
            observers.append(center.addObserver(forName: notification, object: nil, queue: nil) { sent in
                // UIKit posts these on the main thread.
                let field = (sent.object as? NSObject).map { NSStringFromClass(type(of: $0)) } ?? "nobody"
                MainActor.assumeIsolated { note("\(what) (\(field))") }
            })
        }
        // The on-screen keyboard's comings and goings, with where it ends, and the hardware
        // keyboard's as the system announces them.
        for (notification, what) in [
            (UIResponder.keyboardWillShowNotification, "keyboard will show"),
            (UIResponder.keyboardDidShowNotification, "keyboard did show"),
            (UIResponder.keyboardWillHideNotification, "keyboard will hide"),
            (UIResponder.keyboardDidHideNotification, "keyboard did hide"),
        ] {
            observers.append(center.addObserver(forName: notification, object: nil, queue: nil) { sent in
                let frame = (sent.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
                let place = String(format: "y %.0f, %.0f pt high", frame.minY, frame.height)
                MainActor.assumeIsolated { note("\(what) (\(place))") }
            })
        }
        for (notification, what) in [
            (Notification.Name.GCKeyboardDidConnect, "hardware keyboard connected"),
            (Notification.Name.GCKeyboardDidDisconnect, "hardware keyboard disconnected"),
        ] {
            observers.append(center.addObserver(forName: notification, object: nil, queue: nil) { _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { note(what) } }
            })
        }
    }

    /// The last things that reached the app, oldest first, each with how long ago it was.
    public static func inputTrace() -> [String] {
        let now = CACurrentMediaTime()
        return trace.map { String(format: "%.3f s ago: ", now - $0.time) + $0.what }
    }

    public override func sendEvent(_ event: UIEvent) {
        Self.observeTextFields()
        if let presses = event as? UIPressesEvent {
            for press in presses.allPresses where press.phase == .began && press.key != nil {
                Self.keyPressCount += 1
                let keyboard = Self.hardwareKeyboardConnected ? "a hardware keyboard known" : "no hardware keyboard known"
                Self.note(
                    "key \(ParityEvent.quoted(press.key?.characters ?? "")) (first responder: \(Self.name(UIResponder.parityFirstResponder)); \(keyboard))"
                )
            }
        } else if event.type == .touches, let touches = event.allTouches, touches.contains(where: { $0.phase == .ended }) {
            Self.note("touch ended")
        }
        super.sendEvent(event)
    }

    /// Whether the system sees a hardware keyboard.
    static var hardwareKeyboardConnected: Bool { GCKeyboard.coalesced != nil }
}

private extension UIResponder {
    private static weak var noted: UIResponder?

    @objc func ztronParityNoteFirstResponder() {
        UIResponder.noted = self
    }

    /// The app's first responder: an action sent to nobody goes to it.
    @MainActor static var parityFirstResponder: UIResponder? {
        noted = nil
        UIApplication.shared.sendAction(#selector(ztronParityNoteFirstResponder), to: nil, from: nil, for: nil)
        return noted
    }
}
