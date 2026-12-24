import XCTest
import ZTronSearchEngineUIParity

/// A debugging aid, not part of the matrix: runs scripts without comparing and, at every
/// checkpoint, writes what both fields logged, their view hierarchies and layout, and a
/// picture of the stage. Use it to find out why a cell differs.
///
///     TEST_RUNNER_ZTRON_PARITY_DUMP=/tmp/dump TEST_RUNNER_ZTRON_PARITY_SCRIPTS=tap-select \
///       xcodebuild test-without-building ... -only-testing:ParityHostUITests/DiagnosticsUITests
final class DiagnosticsUITests: XCTestCase {
    @MainActor
    func testDumpScripts() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let out = environment["ZTRON_PARITY_DUMP"] else { throw XCTSkip("set ZTRON_PARITY_DUMP to a directory") }
        let direction = ParityDirection(rawValue: environment["ZTRON_PARITY_DIRECTIONS"] ?? "ltr") ?? .ltr
        let input = ParityInput(rawValue: environment["ZTRON_PARITY_INPUTS"] ?? "software") ?? .software
        let scripts = (environment["ZTRON_PARITY_SCRIPTS"] ?? "").split(separator: ",").compactMap { ParityScript(rawValue: String($0)) }
        let remote = try ParityRemote(channelDirectory: URL(fileURLWithPath: out), language: direction.language, region: direction.region)
        var notes: [String] = []
        // ZTRON_PARITY_SYMBOLS=map,wrench: how the reference draws those token icons.
        for symbol in (environment["ZTRON_PARITY_SYMBOLS"] ?? "").split(separator: ",") {
            try remote.send(.dump(name: "symbol-lab-\(symbol)"), timeout: 300)
        }
        // ZTRON_PARITY_TOUCHMAP=clear,tap-select: what one touch does across the first token
        // and the room on both sides of it, from each script's starting state, at rest and
        // while the field is editing. Every touch meets a fresh field.
        let touchMaps = (environment["ZTRON_PARITY_TOUCHMAP"] ?? "").split(separator: ",").compactMap { ParityScript(rawValue: String($0)) }
        if !touchMaps.isEmpty {
            for script in touchMaps {
                for side in FieldSide.allCases {
                    var lines: [String] = []
                    for editing in [false, true] {
                        do {
                            try remote.send(.begin(script.setup))
                            let start = try remote.geometry(side)
                            guard let first = start.tokens[0] else { lines.append("no token"); continue }
                            lines.append("== \(script.rawValue) on the \(side.rawValue), \(editing ? "editing" : "at rest"): token 0 x \(first.x) w \(first.width), \(start.tokens.count) token(s), text \"\(start.text)\", text run \(start.textRun.map { "x \($0.x) w \($0.width)" } ?? "-"), right to left \(start.isRightToLeft)")
                            let w = Double(first.width)
                            let offsets: [Double] = [-6, -3.5, -2.5, -1.2, -0.4, 0.5, w * 0.25, w * 0.5 - 2, w * 0.5 + 2, w * 0.75, w - 0.5, w + 0.4, w + 1.0, w + 2.0, w + 3.5, w + 6]
                            for offset in offsets {
                                try remote.send(.begin(script.setup))
                                if editing { try remote.perform(.setFocus(true), on: side, input: input) }
                                let before = try remote.geometry(side)
                                let token = before.tokens[0] ?? first
                                remote.tap(RectValue(x: Double(token.x) + offset - 1, y: Double(token.midY) - 1, width: 2, height: 2))
                                Thread.sleep(forTimeInterval: 0.7)
                                let after = try remote.geometry(side)
                                let events = after.events.dropFirst(before.events.count).map(\.description).joined(separator: ", ")
                                lines.append(String(
                                    format: "  %+8.2f from the token's left (stage x %.2f): editing %@ -> %@, selected %@ -> %@ | %@",
                                    offset, Double(token.x) + offset, String(before.isEditing), String(after.isEditing),
                                    before.selectedLabels.description, after.selectedLabels.description, events
                                ))
                            }
                        } catch {
                            lines.append("error: \(error)")
                        }
                    }
                    try lines.joined(separator: "\n").write(
                        to: URL(fileURLWithPath: out).appendingPathComponent("touchmap-\(script.rawValue)-\(side.rawValue).txt"), atomically: true, encoding: .utf8
                    )
                }
            }
            remote.app.terminate()
            return
        }
        // ZTRON_PARITY_EDGEMAP=tap-select,clear: what one touch does from the bar's leading edge
        // inward (the bar's margin, the field's padding, the glyph, the first of the content),
        // along the row's middle line, at rest and while the field is editing. Every touch
        // meets a fresh field.
        let edgeMaps = (environment["ZTRON_PARITY_EDGEMAP"] ?? "").split(separator: ",").compactMap { ParityScript(rawValue: String($0)) }
        if !edgeMaps.isEmpty {
            for script in edgeMaps {
                for side in FieldSide.allCases {
                    var lines: [String] = []
                    for editing in [false, true] {
                        do {
                            try remote.send(.begin(script.setup))
                            if editing { try remote.perform(.setFocus(true), on: side, input: input) }
                            let start = try remote.geometry(side)
                            let first = start.tokens[0]
                            lines.append("== \(script.rawValue) on the \(side.rawValue), \(editing ? "editing" : "at rest"): slot x \(start.slot.x) w \(start.slot.width), token 0 \(first.map { "x \($0.x) w \($0.width)" } ?? "-"), text \"\(start.text)\", text run \(start.textRun.map { "x \($0.x) w \($0.width)" } ?? "-"), right to left \(start.isRightToLeft)")
                            let y = first.map { Double($0.midY) } ?? Double(start.textPoint.midY)
                            for step in 0 ..< 22 {
                                let inward = 2 + 3 * Double(step)
                                try remote.send(.begin(script.setup))
                                if editing { try remote.perform(.setFocus(true), on: side, input: input) }
                                let before = try remote.geometry(side)
                                let x = before.isRightToLeft ? Double(before.slot.x + before.slot.width) - inward : Double(before.slot.x) + inward
                                remote.tap(RectValue(x: x - 1, y: y - 1, width: 2, height: 2))
                                Thread.sleep(forTimeInterval: 0.7)
                                let after = try remote.geometry(side)
                                let events = after.events.dropFirst(before.events.count).map(\.description).joined(separator: ", ")
                                lines.append(String(
                                    format: "  %5.1f in from the bar's leading edge (stage x %.2f): editing %@ -> %@, selected %@ -> %@ | %@",
                                    inward, x, String(before.isEditing), String(after.isEditing),
                                    before.selectedLabels.description, after.selectedLabels.description, events
                                ))
                            }
                        } catch {
                            lines.append("error: \(error)")
                        }
                    }
                    try lines.joined(separator: "\n").write(
                        to: URL(fileURLWithPath: out).appendingPathComponent("edgemap-\(script.rawValue)-\(side.rawValue).txt"), atomically: true, encoding: .utf8
                    )
                }
            }
            remote.app.terminate()
            return
        }
        // ZTRON_PARITY_CLEARMAP=clear: what one touch does across the clear button and the
        // room around it, along its middle line and up its middle column, while the field is
        // editing, or at rest with ZTRON_PARITY_CLEARMAP_STATE=rest. Every touch meets a fresh
        // field.
        let clearMaps = (environment["ZTRON_PARITY_CLEARMAP"] ?? "").split(separator: ",").compactMap { ParityScript(rawValue: String($0)) }
        if !clearMaps.isEmpty {
            let atRest = environment["ZTRON_PARITY_CLEARMAP_STATE"] == "rest"
            for script in clearMaps {
                for side in FieldSide.allCases {
                    var lines: [String] = []
                    do {
                        try remote.send(.begin(script.setup))
                        if !atRest { try remote.perform(.setFocus(true), on: side, input: input) }
                        let start = try remote.geometry(side)
                        guard let button = start.clearButton else { lines.append("no clear button"); continue }
                        lines.append("== \(script.rawValue) on the \(side.rawValue), \(atRest ? "at rest" : "editing"): clear button x \(button.x) y \(button.y) w \(button.width) h \(button.height), right to left \(start.isRightToLeft)")
                        let w = Double(button.width), h = Double(button.height)
                        let across: [(String, Double, Double)] = [-40, -34, -30, -26, -24, -22, -20, -16, -12, -10, -8, -6, -4, -2, -0.5, 0.5, w / 2, w - 0.5, w + 0.5, w + 2, w + 4, w + 6, w + 8, w + 10, w + 12, w + 16, w + 20, w + 24]
                            .map { ("x", $0, h / 2) }
                        let up: [(String, Double, Double)] = [-16, -12, -10, -8, -6, -4, -2, -0.5, 0.5, h - 0.5, h + 0.5, h + 2, h + 4, h + 6, h + 8, h + 10, h + 12, h + 16]
                            .map { ("y", w / 2, $0) }
                        for (axis, dx, dy) in across + up {
                            try remote.send(.begin(script.setup))
                            if !atRest { try remote.perform(.setFocus(true), on: side, input: input) }
                            let before = try remote.geometry(side)
                            let target = before.clearButton ?? button
                            remote.tap(RectValue(x: Double(target.x) + dx - 1, y: Double(target.y) + dy - 1, width: 2, height: 2))
                            Thread.sleep(forTimeInterval: 0.7)
                            let after = try remote.geometry(side)
                            let events = after.events.dropFirst(before.events.count).map(\.description).joined(separator: ", ")
                            lines.append(String(
                                format: "  %@ %+7.2f from the button's %@ (stage %.2f, %.2f): text \"%@\" -> \"%@\", tokens %d -> %d | %@",
                                axis, axis == "x" ? dx : dy, axis == "x" ? "left" : "top", Double(target.x) + dx, Double(target.y) + dy,
                                before.text, after.text, before.tokens.count, after.tokens.count, events
                            ))
                        }
                    } catch {
                        lines.append("error: \(error)")
                    }
                    try lines.joined(separator: "\n").write(
                        to: URL(fileURLWithPath: out).appendingPathComponent("clearmap-\(script.rawValue)-\(side.rawValue).txt"), atomically: true, encoding: .utf8
                    )
                }
            }
            remote.app.terminate()
            return
        }
        // ZTRON_PARITY_ACTIONS=blur-with-selected-token,...: elementary actions of the
        // behavior profile, dumped once they are done.
        let actions = (environment["ZTRON_PARITY_ACTIONS"] ?? "").split(separator: ",").compactMap { BehaviorProfile.action(named: String($0)) }
        for action in actions {
            for side in FieldSide.allCases {
                do {
                    try remote.send(.begin(action.setup))
                    for step in action.steps { try remote.perform(step, on: side, input: input) }
                    try remote.send(.dump(name: "action-\(action.name)-\(side.rawValue)"))
                } catch {
                    notes.append("\(action.name) on the \(side.rawValue): \(error)")
                }
            }
        }
        // ZTRON_PARITY_ROWPROBE=5: the scrolled row of every run of five or more of the twelve
        // tokens of `token-overflow`, focused in code, on both fields: the editor's content
        // against the tokens' width (MEASUREMENTS 14.6, cause 13).
        let rowProbe = environment["ZTRON_PARITY_ROWPROBE"].flatMap { Int($0) }
        if let least = rowProbe {
            let all = ParityScript.many
            for count in max(1, min(least, all.count))...all.count {
                for start in 0...(all.count - count) {
                    for side in FieldSide.allCases {
                        let name = "row-\(start)-\(count)-\(side.rawValue)"
                        do {
                            try remote.send(.begin(FieldSetup(tokens: Array(all[start..<(start + count)]))))
                            try remote.perform(.setFocus(true), on: side, input: input)
                            try remote.perform(.settle(0.4), on: side, input: input)
                            try remote.send(.dump(name: name))
                        } catch {
                            notes.append("\(name): \(error)")
                        }
                    }
                }
            }
        }
        if environment["ZTRON_PARITY_SYMBOLS"] != nil || !actions.isEmpty || rowProbe != nil, scripts.isEmpty {
            try notes.joined(separator: "\n").write(to: URL(fileURLWithPath: out).appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
            remote.app.terminate()
            return
        }
        for script in scripts.isEmpty ? ParityScript.allCases : scripts {
            for side in FieldSide.allCases {
                let prefix = "\(script.rawValue)-\(side.rawValue)"
                do {
                    try remote.send(.begin(script.setup))
                    try remote.send(.dump(name: "\(prefix)-0-initial"))
                    try writeAccessibility(remote, side, to: URL(fileURLWithPath: out).appendingPathComponent("\(prefix)-0-initial-ax.json"))
                    var index = 1
                    for action in script.actions {
                        switch action {
                        case .step(let step):
                            try remote.perform(step, on: side, input: input)
                        case .checkpoint(let name):
                            try remote.send(.dump(name: "\(prefix)-\(index)-\(name)"))
                            try writeAccessibility(remote, side, to: URL(fileURLWithPath: out).appendingPathComponent("\(prefix)-\(index)-\(name)-ax.json"))
                            index += 1
                        }
                    }
                } catch {
                    notes.append("\(prefix): \(error)")
                }
            }
        }
        try notes.joined(separator: "\n").write(to: URL(fileURLWithPath: out).appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
        remote.app.terminate()
    }

    /// The accessibility nodes of one field as the driver reads them, with their frames and
    /// depths, which the comparator records but does not print.
    @MainActor
    private func writeAccessibility(_ remote: ParityRemote, _ side: FieldSide, to url: URL) throws {
        let nodes = try remote.accessibilityNodes(of: try remote.geometry(side).containerIdentifier)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(nodes).write(to: url)
    }
}
