import Foundation

/// The sampled behavior profile, held to itself: the sampler records the clone's log and final
/// state of every elementary action next to the reference's (`behavior.cloneEventProfile`,
/// `behavior.cloneFinalStates` in `Samples/ios-<major>.json`), and the reference's record is
/// what the clone's is held to. Nothing compared the two until now (C2-m04-ui-05); this does,
/// with the filters of `EventLogComparator`, as the matrix compares the fields' logs.
public enum ProfileComparator {
    public struct Difference: Hashable, Sendable, CustomStringConvertible {
        public var action: String
        public var detail: String

        public var description: String { "\(action): \(detail)" }
    }

    /// Every action whose clone record differs from the reference's.
    ///
    /// - Parameters:
    ///   - reference: `eventProfile`: the reference's log per action, one description per entry.
    ///   - clone: `cloneEventProfile`.
    ///   - referenceStates: `finalStates`; `cloneStates`: `cloneFinalStates`.
    ///   - comparesTextSelection: `true` for a sample of iOS 18 or later, where the clone
    ///     reports text selection; below that both logs are reduced to token-selection changes.
    public static func differences(
        reference: [String: [String]], clone: [String: [String]], referenceStates: [String: String], cloneStates: [String: String],
        comparesTextSelection: Bool
    ) -> [Difference] {
        var differences: [Difference] = []
        for action in reference.keys.sorted() {
            guard let cloneLog = clone[action] else {
                differences.append(Difference(action: action, detail: "the clone's log was not recorded"))
                continue
            }
            let referenceEvents = reference[action, default: []].map { ($0, ParityEvent(description: $0)) }
            let cloneEvents = cloneLog.map { ($0, ParityEvent(description: $0)) }
            if let unreadable = referenceEvents.first(where: { $0.1 == nil }) {
                differences.append(Difference(action: action, detail: "the reference's log holds an entry that cannot be read: \(unreadable.0)"))
                continue
            }
            if let unreadable = cloneEvents.first(where: { $0.1 == nil }) {
                differences.append(Difference(action: action, detail: "the clone's log holds an entry that cannot be read: \(unreadable.0)"))
                continue
            }
            let comparison = EventLogComparator.compare(
                reference: referenceEvents.compactMap(\.1), clone: cloneEvents.compactMap(\.1), comparesTextSelection: comparesTextSelection
            )
            if let index = comparison.firstDifference {
                let first = index < comparison.comparedReference.count ? comparison.comparedReference[index].description : "(end of log)"
                let second = index < comparison.comparedClone.count ? comparison.comparedClone[index].description : "(end of log)"
                differences.append(Difference(action: action, detail: "log: entry \(index) is \(first) on the reference, \(second) on the clone"))
            } else if comparison.sentinelLeaked {
                differences.append(Difference(action: action, detail: "log: the clone's log carries the sentinel U+200B"))
            }
            if let state = referenceStates[action], let other = cloneStates[action], state != other {
                differences.append(Difference(action: action, detail: "state: reference \(state), clone \(other)"))
            }
        }
        return differences
    }
}

public extension ParityEvent {
    /// The event a line of a sampled log stands for: the inverse of `description`, which is
    /// how the samples store the logs. `nil` for a line that is not an event.
    init?(description: String) {
        var reader = Reader(description)
        guard let event = reader.event(), reader.isAtEnd else { return nil }
        self = event
    }

    /// A reader of the `description` grammar, one event per line.
    private struct Reader {
        private let characters: [Character]
        private var position = 0

        init(_ text: String) {
            characters = Array(text)
        }

        var isAtEnd: Bool { position == characters.count }

        private mutating func take(_ literal: String) -> Bool {
            let expected = Array(literal)
            guard position + expected.count <= characters.count, Array(characters[position..<(position + expected.count)]) == expected else {
                return false
            }
            position += expected.count
            return true
        }

        private mutating func bool() -> Bool? {
            if take("true") { return true }
            if take("false") { return false }
            return nil
        }

        private mutating func integer() -> Int? {
            var digits = ""
            if position < characters.count, characters[position] == "-" {
                digits.append("-")
                position += 1
            }
            while position < characters.count, characters[position].isNumber {
                digits.append(characters[position])
                position += 1
            }
            return Int(digits)
        }

        /// A string literal as `ParityEvent.quoted` or Swift's `debugDescription` writes it.
        private mutating func quoted() -> String? {
            guard take("\"") else { return nil }
            var result = ""
            while position < characters.count {
                let character = characters[position]
                position += 1
                switch character {
                case "\"":
                    return result
                case "\\":
                    guard position < characters.count else { return nil }
                    let escaped = characters[position]
                    position += 1
                    switch escaped {
                    case "\"": result.append("\"")
                    case "\\": result.append("\\")
                    case "n": result.append("\n")
                    case "t": result.append("\t")
                    case "r": result.append("\r")
                    case "0": result.append("\0")
                    case "u":
                        guard take("{") else { return nil }
                        var hex = ""
                        while position < characters.count, characters[position] != "}" {
                            hex.append(characters[position])
                            position += 1
                        }
                        guard take("}"), let value = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(value) else { return nil }
                        result.unicodeScalars.append(scalar)
                    default: return nil
                    }
                default:
                    result.append(character)
                }
            }
            return nil
        }

        private mutating func strings() -> [String]? {
            guard take("[") else { return nil }
            var result: [String] = []
            if take("]") { return result }
            while true {
                guard let element = quoted() else { return nil }
                result.append(element)
                if take("]") { return result }
                guard take(", ") else { return nil }
            }
        }

        mutating func event() -> ParityEvent? {
            if take("shouldBeginEditing(") {
                guard let allowed = bool(), take(")") else { return nil }
                return .shouldBeginEditing(allowed: allowed)
            }
            if take("didBeginEditing") { return .didBeginEditing }
            if take("shouldEndEditing(") {
                guard let allowed = bool(), take(")") else { return nil }
                return .shouldEndEditing(allowed: allowed)
            }
            if take("didEndEditing") { return .didEndEditing }
            if take("shouldChange(") {
                guard let location = integer(), take(", "), let length = integer(), take(", "), let replacement = quoted(), take(", "),
                      let allowed = bool(), take(")") else { return nil }
                return .shouldChange(location: location, length: length, replacement: replacement, allowed: allowed)
            }
            if take("editingChanged(") {
                guard let text = quoted(), take(")") else { return nil }
                return .editingChanged(text: text)
            }
            if take("didChangeSelection(tokens: ") {
                guard let tokens = strings(), take(", text: ") else { return nil }
                if take("-)") { return .didChangeSelection(tokens: tokens, textLocation: nil, textLength: nil) }
                guard let location = integer(), take("+"), let length = integer(), take(")") else { return nil }
                return .didChangeSelection(tokens: tokens, textLocation: location, textLength: length)
            }
            if take("shouldClear(") {
                guard let allowed = bool(), take(")") else { return nil }
                return .shouldClear(allowed: allowed)
            }
            if take("shouldReturn") { return .shouldReturn }
            if take("editingDidEndOnExit") { return .editingDidEndOnExit }
            if take("tokensChanged(") {
                guard let labels = strings(), take(")") else { return nil }
                return .tokensChanged(labels)
            }
            if take("cancelButtonClicked") { return .cancelButtonClicked }
            return nil
        }
    }
}
