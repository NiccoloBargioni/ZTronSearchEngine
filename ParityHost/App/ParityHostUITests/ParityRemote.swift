import XCTest
import ZTronSearchEngineUIParity

/// The UI-test side of the channel: launches the host app, sends it commands, and performs the
/// steps of a script with real touches and key events.
@MainActor
final class ParityRemote {
    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    let app: XCUIApplication
    let channel: ParityChannel
    private var nextRequest = 1
    /// Where the keys of the on-screen keyboard are, once looked up: the keyboard does not
    /// move while the app runs, and finding a key costs more than touching it.
    private var keyFrames: [String: RectValue] = [:]
    /// The name under which each special key of the hardware keyboard reached a field.
    private var hardwareKeys: [String: String] = [:]

    /// Launches the host app in a language and region, with a fresh channel directory.
    init(channelDirectory: URL, language: String, region: String) throws {
        try? FileManager.default.removeItem(at: channelDirectory)
        try FileManager.default.createDirectory(at: channelDirectory, withIntermediateDirectories: true)
        channel = ParityChannel(directory: channelDirectory)
        app = XCUIApplication()
        app.launchEnvironment[ParityHost.channelVariable] = channelDirectory.path
        app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", "\(language)_\(region)"]
        app.launch()
    }

    /// Sends one command and waits for the app's answer.
    @discardableResult
    func send(_ command: ParityCommand, timeout: TimeInterval = 30) throws -> ParityResponse {
        let id = nextRequest
        nextRequest += 1
        try channel.write(ParityRequest(id: id, command: command), to: channel.requestURL(id))
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let response = channel.read(ParityResponse.self, from: channel.responseURL(id)) {
                try? FileManager.default.removeItem(at: channel.requestURL(id))
                try? FileManager.default.removeItem(at: channel.responseURL(id))
                if let error = response.error { throw Failure(description: "the host app answered \(Self.name(of: command)) with: \(error)") }
                return response
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        throw Failure(description: "the host app did not answer \(Self.name(of: command)) within \(Int(timeout)) s")
    }

    private static func name(of command: ParityCommand) -> String {
        String(String(describing: command).prefix { $0 != "(" })
    }

    func geometry(_ side: FieldSide) throws -> FieldGeometry {
        guard let geometry = try send(.geometry(side: side)).geometry else {
            throw Failure(description: "the host app reported no geometry for the \(side.rawValue)")
        }
        return geometry
    }

    // MARK: Input

    /// A real touch at the middle of a rectangle of the screen, in points.
    func tap(_ rect: RectValue) {
        timed { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: rect.midX, dy: rect.midY)).tap() }
    }

    /// One key event of a hardware keyboard.
    private func pressKey(_ key: String) {
        timed { app.typeKey(key, modifierFlags: []) }
    }

    /// The same key, sent as typed text: XCUITest turns it into the HID usage of the key
    /// (`typeKey` with the delete key's name delivers nothing to an iOS simulator).
    private func typeKeyAsText(_ key: String) {
        timed { app.typeText(key) }
    }

    /// Whether `absorbHardwareKeyboardAnnouncement` has run for this app process.
    private(set) var hardwareKeyboardAnnounced = false

    /// `ZTRON_PARITY_KEY_DELAY` (seconds, none by default): a wait before the first hardware
    /// key of a typing step, for experiments on the keys that reach no field (X22).
    private static let hardwareKeyDelay = ProcessInfo.processInfo.environment["ZTRON_PARITY_KEY_DELAY"].flatMap { TimeInterval($0) } ?? 0

    /// `ZTRON_PARITY_KEY_RETRY=1` (off by default): a typing step's first hardware key is
    /// typed alone, and once more if the app saw its press and no field took it; the run's log
    /// names every key typed again. An experiment on X22 too: a cell that needed it is not one
    /// the matrix as it stands would have passed.
    private static let retypesLostFirstKey = ProcessInfo.processInfo.environment["ZTRON_PARITY_KEY_RETRY"] == "1"

    /// Types one hardware key into a focused field of a throwaway setup and expects nothing
    /// of it. `ParityMatrixUITests.testPrepareHardwareKeyboard` provokes the simulator's
    /// "keyboard detected" announcement once per simulator, which is enough on iOS 17 and 18;
    /// on iOS 26 the announcement came again at the first key that reached a field of a later
    /// app process, in an alert of the home screen that vanished within two seconds, and
    /// XCUITest's interruption handling then failed to find it and ended the whole test
    /// (26.0 and 26.5 in the run of 2026-11-19; 26.1 and 26.2 were spared). The first
    /// hardware key of every app process therefore goes to a field nobody measures, under an
    /// expected failure, before the first hardware cell.
    func absorbHardwareKeyboardAnnouncement() {
        guard !hardwareKeyboardAnnounced else { return }
        hardwareKeyboardAnnounced = true
        let options = XCTExpectedFailure.Options()
        options.isStrict = false
        XCTExpectFailure("the first hardware key of an app process may raise the system's keyboard announcement", options: options) {
            do {
                try send(.begin(FieldSetup()))
                try perform(.tapField, on: .reference, input: .hardware)
                try perform(.type("a"), on: .reference, input: .hardware)
            } catch {
                // The key was not delivered, or the app was interrupted: either way the
                // announcement, if there was one, is over. The next cell starts afresh.
            }
        }
    }

    /// The app stopped reporting itself idle. Before every event XCUITest waits for the app to
    /// be idle, a minute at most; now and then an app process gets into a state in which it
    /// never reports that again, and every event from then on costs that minute. The process
    /// is of no further use: the cell under way is not counted, and the next gets a fresh app.
    private(set) var isStalled = false

    private func timed(_ event: () -> Void) {
        let start = Date()
        event()
        if Date().timeIntervalSince(start) > 30 { isStalled = true }
    }

    /// Keys go to whatever has focus, so a step that types first makes sure it is the field.
    /// Returns how many entries the field's log holds.
    @discardableResult
    private func requireFocus(_ side: FieldSide, for step: ScriptStep) throws -> Int {
        let state = try geometry(side)
        guard state.isEditing else {
            throw Failure(description: "the \(side.rawValue) does not have keyboard focus for \(step)")
        }
        return state.events.count
    }

    /// Presses a key of the hardware keyboard that is not a character: delete, return.
    ///
    /// XCUITest names these keys in more than one way and not every name reaches an iOS
    /// simulator, so the names are tried in turn until the field's log shows the key arrived;
    /// the one that worked is used from then on. The scripts press these keys only where the
    /// reference logs something for them. A key no name delivers is reported as undelivered,
    /// which makes the cell not runnable: it must never count as a pass that neither field
    /// was given the key.
    private func pressHardwareKey(_ name: String, _ candidates: [String], on side: FieldSide, logged: Int) throws {
        let attempts = hardwareKeys[name].map { [$0] }
            ?? candidates.map { "key:" + $0 } + candidates.map { "text:" + $0 }
        for attempt in attempts {
            let key = String(attempt.drop { $0 != ":" }.dropFirst())
            if attempt.hasPrefix("text:") { typeKeyAsText(key) } else { pressKey(key) }
            if try geometry(side).events.count > logged {
                hardwareKeys[name] = attempt
                return
            }
        }
        throw Failure(description: "\(ParitySession.undeliveredKeyMarker) \(name) key to the \(side.rawValue)")
    }

    /// Touches a key of the on-screen keyboard.
    private func tapSoftwareKey(_ name: String) throws {
        if let frame = keyFrames[name] {
            tap(frame)
            return
        }
        let key = app.keyboards.keys[name]
        if !key.waitForExistence(timeout: 3) {
            // The scripts type the same Latin text under every layout direction. Under an
            // Arabic interface the keyboard comes up Arabic: go on to the next keyboard, as a
            // user would, until the key is there.
            let next = app.keyboards.buttons["Next keyboard"]
            var switches = 0
            while !key.exists, next.exists, switches < 3 {
                next.tap()
                keyFrames.removeAll()
                switches += 1
                _ = key.waitForExistence(timeout: 2)
            }
        }
        guard key.exists else {
            throw Failure(description: "\(ParitySession.missingKeyMarker) \"\(name)\" key")
        }
        let frame = RectValue(try onScreenFrame(of: key, named: name))
        keyFrames[name] = frame
        tap(frame)
    }

    /// A key's frame, once the key is on the screen. The keyboard of a simulator that saw a
    /// hardware keyboard last (`HardwareKeyboardLastSeen` in its keyboard preferences) exists
    /// after a boot but stays below the screen's bottom edge, until a hardware key has been
    /// typed in that boot: a touch at the key's frame reaches nothing, and the script failed
    /// with "the software keyboard delivered nothing" (17.5 iPhone 15: "m" at y 990 on a screen
    /// 852 pt tall for the six seconds it was watched, 699 where the keyboard is up). Such a
    /// key is reported as one the keyboard does not show, which makes the cell not runnable;
    /// `matrix.py` types a hardware key before the cells of every run.
    private func onScreenFrame(of key: XCUIElement, named name: String) throws -> CGRect {
        let screen = app.frame
        var frame = key.frame
        func isOnScreen() -> Bool { screen.isEmpty || screen.contains(CGPoint(x: frame.midX, y: frame.midY)) }
        // The keyboard may still be sliding in.
        let deadline = Date().addingTimeInterval(4)
        while !isOnScreen(), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.2)
            frame = key.frame
        }
        guard isOnScreen() else {
            throw Failure(description: "\(ParitySession.missingKeyMarker) \(name == "\n" ? "return" : "\"\(name)\"") key on the screen: "
                + "it is at y \(Int(frame.midY.rounded())) and the screen is \(Int(screen.height.rounded())) pt tall, the keyboard is put away")
        }
        return frame
    }

    /// Touches the return key. The field asks for a search key, so that is what the key is
    /// called; on a phone it is also the keyboard's last button, which serves where the name
    /// does not (a localized keyboard). On an iPad the last button puts the keyboard away,
    /// so there the key has to be found by name.
    private func tapReturnKey() throws {
        if let frame = keyFrames["\n"] {
            tap(frame)
            return
        }
        let buttons = app.keyboards.buttons
        guard buttons.firstMatch.waitForExistence(timeout: 3) else {
            throw Failure(description: "\(ParitySession.missingKeyMarker) return key")
        }
        var key = buttons.element(boundBy: buttons.count - 1)
        for name in ["Search", "search", "Return", "return"] where buttons[name].exists {
            key = buttons[name]
            break
        }
        let frame = RectValue(try onScreenFrame(of: key, named: "\n"))
        keyFrames["\n"] = frame
        tap(frame)
    }

    /// Performs one step on one field the way a user would: touches for taps, and for keys
    /// either taps on the on-screen keyboard or key events of a hardware keyboard.
    func perform(_ step: ScriptStep, on side: FieldSide, input: ParityInput) throws {
        switch step {
        case .tapField:
            tap(try geometry(side).textPoint)
        case .tapToken(let index), .tapTokenTrailingHalf(let index):
            let state = try geometry(side)
            guard let token = state.tokens[index] else {
                throw Failure(description: "the \(side.rawValue) shows no token \(index) to tap")
            }
            // A quarter of the way in from the leading edge, or from the trailing one.
            var fraction = 0.25
            if case .tapTokenTrailingHalf = step { fraction = 0.75 }
            if state.isRightToLeft { fraction = 1 - fraction }
            tap(RectValue(x: token.x + token.width * fraction - 1, y: token.midY - 1, width: 2, height: 2))
        case .tapText:
            let state = try geometry(side)
            guard let run = state.textRun else {
                throw Failure(description: "the \(side.rawValue) shows no text to tap")
            }
            let fraction = state.isRightToLeft ? 0.25 : 0.75
            tap(RectValue(x: run.x + run.width * fraction - 1, y: run.midY - 1, width: 2, height: 2))
        case .tapClear:
            guard let clear = try geometry(side).clearButton else {
                throw Failure(description: "the \(side.rawValue) shows no clear button to tap")
            }
            tap(clear)
        case .tapCancel:
            guard let cancel = try geometry(side).cancelButton else {
                throw Failure(description: "the \(side.rawValue) shows no Cancel button to tap")
            }
            tap(cancel)
        case .type(let text):
            let logged = try requireFocus(side, for: step)
            if input == .hardware, Self.hardwareKeyDelay > 0 { Thread.sleep(forTimeInterval: Self.hardwareKeyDelay) }
            var rest = Substring(text)
            if input == .hardware, Self.retypesLostFirstKey, let first = rest.popFirst() {
                // The experiment of X22: the first key alone, and once more if it is lost. Lost
                // is: the app's window has seen the press and the field has logged nothing 0.3 s
                // later (a key that arrives changes the text within 30 ms of its press). The
                // second press goes out while the keyboard the first one announced is still
                // there; it is gone about a second after a key.
                let seen = try geometry(side).keyPresses ?? 0
                pressKey(String(first))
                var reached = false
                var pressedAt: Date?
                let deadline = Date().addingTimeInterval(2)
                while Date() < deadline {
                    let state = try geometry(side)
                    if state.events.count > logged {
                        reached = true
                        break
                    }
                    if pressedAt == nil, (state.keyPresses ?? 0) > seen { pressedAt = Date() }
                    if let pressedAt, Date().timeIntervalSince(pressedAt) > 0.3 { break }
                    Thread.sleep(forTimeInterval: 0.05)
                }
                if !reached {
                    pressKey(String(first))
                    let when = pressedAt == nil ? "the app saw no press of it" : "the app saw its press"
                    print("ZTRON_PARITY_KEY_RETRY: \(side.rawValue): the first key of \(step) reached nothing (\(when)) and was typed again")
                }
            }
            for character in rest {
                switch input {
                case .hardware: pressKey(String(character))
                case .software: try tapSoftwareKey(character == " " ? "space" : String(character))
                }
            }
            // A typed character always shows in the log; if nothing did, the keys went nowhere.
            // A key's event can reach the app after the request for the log does, which a
            // script of one key shows (`type("x")`): the log is read again for two seconds
            // before the keys count as lost.
            var arrived = try geometry(side).events.count > logged
            let deadline = Date().addingTimeInterval(2)
            while !arrived, Date() < deadline {
                Thread.sleep(forTimeInterval: 0.2)
                arrived = try geometry(side).events.count > logged
            }
            guard arrived else {
                keyFrames.removeAll()
                // What did reach the app, for the report (X22).
                let trace = (try? geometry(side).inputTrace ?? []) ?? []
                let seen = trace.isEmpty ? "" : "; the app saw: " + trace.suffix(22).joined(separator: " | ")
                throw Failure(description: "the \(input.rawValue) keyboard delivered nothing to the \(side.rawValue) for \(step)\(seen)")
            }
        case .backspace:
            let state = try requireFocus(side, for: step)
            switch input {
            case .hardware:
                try pressHardwareKey("delete", [XCUIKeyboardKey.delete.rawValue, "\u{8}", "\u{7F}"], on: side, logged: state)
            case .software: try tapSoftwareKey("delete")
            }
        case .submit:
            let state = try requireFocus(side, for: step)
            switch input {
            case .hardware:
                try pressHardwareKey("return", [XCUIKeyboardKey.return.rawValue, "\r", "\n", XCUIKeyboardKey.enter.rawValue], on: side, logged: state)
            case .software: try tapReturnKey()
            }
        case .setFocus, .settle, .watchAnimation, .insertToken, .removeToken, .convertText:
            try send(.perform(side: side, step: step))
        }
    }

    // MARK: Accessibility

    /// The accessibility tree under one field, as the accessibility runtime hands it to
    /// XCUITest: every node below the field's container, in order.
    ///
    /// Buttons, images, links and static texts are leaves: an assistive technology lands on
    /// the button, never on the label inside it, so what a toolkit builds a leaf from is not
    /// part of the tree. A text field is not a leaf: its glyph, its tokens and its clear button
    /// are elements of their own.
    func accessibilityNodes(of identifier: String) throws -> [AccessibilityNode] {
        let container = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        guard container.exists else {
            throw Failure(description: "the accessibility tree has no element identified \(identifier)")
        }
        let leaves: Set<XCUIElement.ElementType> = [.button, .image, .icon, .link, .staticText, .switch, .toggle, .slider]
        func text(_ value: String?) -> String? {
            // No string and an empty string say the same thing to a user: nothing.
            (value ?? "").isEmpty ? nil : value
        }
        var nodes: [AccessibilityNode] = []
        func visit(_ snapshot: XCUIElementSnapshot, depth: Int) {
            for child in snapshot.children {
                nodes.append(AccessibilityNode(
                    type: Self.name(of: child.elementType), label: child.label,
                    value: text((child.value as? String) ?? (child.value as? NSNumber)?.stringValue),
                    placeholder: text(child.placeholderValue), identifier: child.identifier, isSelected: child.isSelected,
                    isEnabled: child.isEnabled, depth: depth, frame: RectValue(child.frame)
                ))
                if !leaves.contains(child.elementType) { visit(child, depth: depth + 1) }
            }
        }
        visit(try container.snapshot(), depth: 0)
        return nodes
    }

    private static func name(of type: XCUIElement.ElementType) -> String {
        switch type {
        case .other: return "Other"
        case .group: return "Group"
        case .button: return "Button"
        case .link: return "Link"
        case .image: return "Image"
        case .icon: return "Icon"
        case .searchField: return "SearchField"
        case .textField: return "TextField"
        case .secureTextField: return "SecureTextField"
        case .textView: return "TextView"
        case .staticText: return "StaticText"
        case .scrollView: return "ScrollView"
        case .cell: return "Cell"
        case .switch: return "Switch"
        case .toggle: return "Toggle"
        case .slider: return "Slider"
        case .keyboard: return "Keyboard"
        case .key: return "Key"
        default: return "Type\(type.rawValue)"
        }
    }

    // MARK: Cells

    /// Runs one cell: the script on the reference, then on the clone, with a capture at every
    /// checkpoint, and then the app's comparison of the two.
    func run(_ cell: ParityCell, options: FinishOptions) throws -> CellSummary {
        var options = options
        let script = cell.script
        try send(.begin(script.setup))
        for side in FieldSide.allCases {
            do {
                if side == .clone { try send(.rebuild(script.setup)) }
                let identifier = try geometry(side).containerIdentifier
                try send(.capture(side: side, checkpoint: "initial", nodes: try accessibilityNodes(of: identifier)))
                for action in script.actions {
                    switch action {
                    case .step(let step):
                        try perform(step, on: side, input: cell.input)
                        if isStalled {
                            throw Failure(description: "\(ParitySession.stalledMarker): XCUITest waited more than 30 s for it before \(step)")
                        }
                    case .checkpoint(let name):
                        try send(.capture(side: side, checkpoint: name, nodes: try accessibilityNodes(of: identifier)))
                    }
                }
            } catch {
                options.driverProblems.append("\(side.rawValue): \(error)")
            }
            if isStalled { break }
        }
        guard let summary = try send(.finish(cell: cell, options: options)).summary else {
            throw Failure(description: "the host app reported no result for the cell")
        }
        return summary
    }
}
