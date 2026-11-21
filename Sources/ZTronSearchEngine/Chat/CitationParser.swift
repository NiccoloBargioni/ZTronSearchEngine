import Foundation
import NaturalLanguage

/// Finds `[kind:id]` citations in a stream of generated text (specification section 14.3).
///
/// Text arrives in arbitrary pieces, so a marker can straddle any number of deltas. The parser
/// holds back only what could still become a marker, and releases everything else at once.
/// Markers never reach the transcript text: one that names a source becomes a citation, one
/// that does not is dropped (and reported by the caller).
///
/// A marker is `[kind:id]` with the kind before the *first* colon and the id everything after
/// it, so ids that contain colons, which the engine's own `.verbatim` and `.prefixed` identities
/// produce, are cited. A bracket whose kind is not one of the schema's is still a citation
/// attempt, dropped and reported as unknown; only brackets without a colon, with an empty or
/// multi-word kind, or with a line break inside are ordinary text.
struct CitationParser {
    enum Output: Equatable {
        case text(String)
        /// A `[kind:id]` whose id is among the sources.
        case citation(SearchableID)
        /// A `[kind:id]` whose id is not among the sources, or whose kind is not one of the
        /// schema's (reported as `kind:id`). Dropped from the text.
        case unknown(String)
    }

    /// Longest marker body the parser waits for before deciding the bracket is ordinary text.
    static let maximumMarkerLength = 160

    private let sources: Set<SearchableID>
    private let isKind: (String) -> Bool
    /// Text after an unclosed `[`, bracket included.
    private var pending = ""

    /// - Parameters:
    ///   - sources: ids that may be cited.
    ///   - isKind: whether a string is the raw value of one of the schema's kinds.
    init(sources: Set<SearchableID>, isKind: @escaping (String) -> Bool) {
        self.sources = sources
        self.isKind = isKind
    }

    mutating func consume(_ delta: String) -> [Output] {
        var outputs: [Output] = []
        var text = ""
        func flushText() {
            if !text.isEmpty {
                outputs.append(.text(text))
                text = ""
            }
        }
        for character in delta {
            if pending.isEmpty {
                if character == "[" {
                    pending = "["
                } else {
                    text.append(character)
                }
                continue
            }
            if character == "]" {
                let body = String(pending.dropFirst())
                pending = ""
                switch marker(in: body) {
                case .known(let id)?:
                    flushText()
                    outputs.append(.citation(id))
                case .unknown(let raw)?:
                    flushText()
                    outputs.append(.unknown(raw))
                case nil:
                    text.append("[" + body + "]")
                }
                continue
            }
            if character == "[" || character.isNewline || pending.count > Self.maximumMarkerLength {
                // Not a marker after all: release what was held, and start over on a new bracket.
                text.append(pending)
                pending = ""
                if character == "[" {
                    pending = "["
                } else {
                    text.append(character)
                }
                continue
            }
            pending.append(character)
            // At the first colon the kind is complete: a bracket that does not open with one
            // word is ordinary text and need not be held any longer.
            if character == ":" {
                let before = pending.dropFirst().dropLast()
                if !before.contains(":"), !Self.isKindToken(before.trimmingCharacters(in: .whitespaces)) {
                    text.append(pending)
                    pending = ""
                }
            }
        }
        flushText()
        return outputs
    }

    /// The end of the stream: whatever was held back is ordinary text.
    mutating func finish() -> [Output] {
        guard !pending.isEmpty else { return [] }
        defer { pending = "" }
        return [.text(pending)]
    }

    private enum Marker {
        case known(SearchableID)
        case unknown(String)
    }

    /// What a closed `kind:id` body is, or `nil` when it is not a citation attempt.
    private func marker(in body: String) -> Marker? {
        guard let colon = body.firstIndex(of: ":") else { return nil }
        let kind = body[..<colon].trimmingCharacters(in: .whitespaces)
        let id = body[body.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        guard Self.isKindToken(kind), !id.isEmpty else { return nil }
        guard isKind(kind) else { return .unknown(kind + ":" + id) }
        let identifier = SearchableID(id)
        return sources.contains(identifier) ? .known(identifier) : .unknown(id)
    }

    /// A kind is one word: not empty and without whitespace inside.
    static func isKindToken<S: StringProtocol>(_ text: S) -> Bool {
        !text.isEmpty && !text.contains(where: \.isWhitespace)
    }
}

/// Assembles a grounded prompt inside the token budget (specification section 14.3, step 2).
///
/// Order: host system prompt, grounding instructions, the sources block, history trimmed
/// oldest-first, then the message. The message and the sources are never trimmed; history is.
///
/// Every message costs its content tokens plus the chat template's tokens per message, and
/// every prompt the template's tokens per prompt (``ChatTemplateOverhead``): the runtime renders
/// the template around the contents, and the budget must hold for what it renders.
struct PromptAssembler {
    static let groundingInstructions = """
        Answer only from the sources below, never from your own knowledge, not even for simple facts. \
        Every sentence that uses a source ends with that source's marker, the [kind:id] at the start of its line, copied exactly. \
        If no source covers the question, reply only: The sources do not cover this question.

        Example sources:
        [tool:example-tool-1] Lamp Finder, A small utility that finds and polishes lamps.
        Example question: Can the Lamp Finder polish a lamp?
        Example answer: Yes, the Lamp Finder polishes lamps [tool:example-tool-1].
        Example question: How far away is the moon?
        Example answer: The sources do not cover this question.
        """

    static let ungroundedInstructions = "Answer from the conversation alone."

    struct Assembly: Equatable {
        var messages: [ChatMessage]
        /// The estimated tokens of the rendered prompt: contents plus template overhead.
        var promptTokens: Int
        /// History messages left out, oldest first.
        var droppedHistory: Int
    }

    enum Failure: Error, Equatable {
        /// The system prompt, the sources and the message alone exceed the budget.
        case exceedsBudget(required: Int, budget: Int)
    }

    /// Tokens available to the prompt: `contextWindow - maxNewTokens - margin`.
    let budget: Int
    /// What the runtime's chat template adds per message and per prompt.
    let overhead: ChatTemplateOverhead
    let countTokens: (String) async -> Int

    init(budget: Int, overhead: ChatTemplateOverhead, countTokens: @escaping (String) async -> Int) {
        self.budget = budget
        self.overhead = overhead
        self.countTokens = countTokens
    }

    func assemble(system: String?, sources: [String], grounded: Bool, history: [ChatMessage], message: String) async throws -> Assembly {
        var systemParts: [String] = []
        if let system = SearchProjector.nonEmpty(system) { systemParts.append(system) }
        if grounded {
            systemParts.append(Self.groundingInstructions)
            systemParts.append("Sources:\n" + (sources.isEmpty ? "(none)" : sources.joined(separator: "\n")))
        } else {
            systemParts.append(Self.ungroundedInstructions)
        }
        let systemMessage = ChatMessage(role: .system, content: systemParts.joined(separator: "\n\n"))
        let userMessage = ChatMessage(role: .user, content: message)

        let fixed = overhead.tokensPerPrompt + (await cost(of: systemMessage)) + (await cost(of: userMessage))
        guard fixed <= budget else { throw Failure.exceedsBudget(required: fixed, budget: budget) }

        // Keep the most recent history that fits; drop from the oldest end.
        var kept: [ChatMessage] = []
        var used = fixed
        for entry in history.reversed() {
            let cost = await cost(of: entry)
            if used + cost > budget { break }
            used += cost
            kept.append(entry)
        }
        kept.reverse()
        return Assembly(
            messages: [systemMessage] + kept + [userMessage],
            promptTokens: used,
            droppedHistory: history.count - kept.count
        )
    }

    /// What one message costs once rendered: its content plus the template's per-message tokens.
    private func cost(of message: ChatMessage) async -> Int {
        await countTokens(message.content) + overhead.tokensPerMessage
    }

    /// Cuts a rendered source down to `limit` tokens, on a word boundary of `language`.
    ///
    /// Word boundaries come from `NLTokenizer`, so a caption in a script written without word
    /// spacing (Japanese, Chinese, Thai) is cut inside it instead of being dropped whole.
    static func truncate(_ text: String, toTokens limit: Int, language: String? = nil, countTokens: (String) async -> Int) async -> String {
        if await countTokens(text) <= limit { return text }
        let ends = wordEnds(in: text, language: language)
        var low = 0
        var high = ends.count
        // The longest prefix that ends on a word boundary and fits.
        while low < high {
            let middle = (low + high + 1) / 2
            if await countTokens(String(text[..<ends[middle - 1]])) <= limit {
                low = middle
            } else {
                high = middle - 1
            }
        }
        guard low > 0 else { return "" }
        return String(text[..<ends[low - 1]])
    }

    /// Where the words of `text` end, in order: `NLTokenizer` boundaries for the language, or
    /// whitespace boundaries when it finds no words at all.
    static func wordEnds(in text: String, language: String?) -> [String.Index] {
        let tokenizer = NLTokenizer(unit: .word)
        let key = TokenizerSession.languageKey(for: language)
        if !key.isEmpty { tokenizer.setLanguage(NLLanguage(rawValue: key)) }
        tokenizer.string = text
        var ends: [String.Index] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            if ends.last != range.upperBound { ends.append(range.upperBound) }
            return true
        }
        if ends.isEmpty {
            var inWord = false
            var index = text.startIndex
            while index < text.endIndex {
                let isSpace = text[index].isWhitespace
                if inWord, isSpace { ends.append(index) }
                inWord = !isSpace
                index = text.index(after: index)
            }
            if inWord { ends.append(text.endIndex) }
        }
        return ends
    }
}
