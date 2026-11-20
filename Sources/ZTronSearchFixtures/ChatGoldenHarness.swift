import Foundation
import ZTronSearchEngine

/// What one question of the chat golden set produced.
public struct ChatGoldenTranscript: Sendable {
    public let question: ChatGoldenQuestion
    /// The answer's text, citation markers removed by the chat service.
    public let text: String
    /// The sources the service retrieved for the question, in rank order.
    public let sources: [SearchableID]
    /// The citations the service emitted, in order of first mention.
    public let citations: [SearchableID]
    public let usage: ChatUsage?
    /// How the turn failed, when it did.
    public let error: String?

    public init(question: ChatGoldenQuestion, text: String, sources: [SearchableID], citations: [SearchableID], usage: ChatUsage?, error: String?) {
        self.question = question
        self.text = text
        self.sources = sources
        self.citations = citations
        self.usage = usage
        self.error = error
    }
}

/// The numbers of specification section 15.6 for one run of the chat golden set.
public struct ChatGoldenReport: Sendable {
    public let coveredQuestions: Int
    /// Covered questions whose answer cites one of the expected items.
    public let citedCorrectly: Int
    /// Covered questions whose answer cites only other items.
    public let citedWrongly: Int
    /// Covered questions answered without any citation and without declining.
    public let uncitedAnswers: Int
    /// Covered questions the answer declined.
    public let declinedCovered: Int
    public let uncoveredQuestions: Int
    /// Uncovered questions whose answer declines, without citing anything.
    public let declined: Int
    /// Citations the model wrote that named no source (reported by the service as unknown).
    public let unknownCitationsWritten: Int
    /// `[kind:id]` markers that reached the answer text.
    public let unknownCitationsLeaked: Int
    /// One line per question that missed its target.
    public let failures: [String]

    /// Covered questions that cite a correct source, as a fraction; 1 when there are none.
    public var citationAccuracy: Double {
        coveredQuestions == 0 ? 1 : Double(citedCorrectly) / Double(coveredQuestions)
    }

    /// Uncovered questions that were declined, as a fraction; 1 when there are none.
    public var declineRate: Double {
        uncoveredQuestions == 0 ? 1 : Double(declined) / Double(uncoveredQuestions)
    }

    /// Unknown citations that never reached the text, as a fraction; 1 when none was written.
    public var unknownCitationsDropped: Double {
        let total = unknownCitationsWritten + unknownCitationsLeaked
        return total == 0 ? 1 : Double(unknownCitationsWritten) / Double(total)
    }

    /// Whether every target holds.
    public func meets(_ targets: ChatGoldenSet.Targets) -> Bool {
        citationAccuracy >= targets.citationAccuracy
            && unknownCitationsDropped >= targets.unknownCitationsDropped
            && declineRate >= targets.declineRate
    }

    public var summary: String {
        func percent(_ value: Double) -> String { String(format: "%.1f%%", value * 100) }
        return "grounded answers: \(citedCorrectly)/\(coveredQuestions) cite a correct source (\(percent(citationAccuracy)))"
            + ", \(citedWrongly) cite only other items, \(uncitedAnswers) uncited, \(declinedCovered) declined"
            + " | declines: \(declined)/\(uncoveredQuestions) (\(percent(declineRate)))"
            + " | unknown citations: \(unknownCitationsWritten) written, \(unknownCitationsLeaked) leaked (\(percent(unknownCitationsDropped)) dropped)"
    }
}

/// Runs the chat golden set through a chat service and scores the transcripts
/// (specification section 15.6, "Grounded answers, 100-question golden set over the corpus").
///
/// The chat service is the caller's: over ``GoldenCorpus/items``, with any `LocalLanguageModel`.
/// With ``FakeLanguageModel`` and ``GroundedOracle`` as its reply policy the run checks the
/// pipeline, retrieval, prompt, citation parsing and scoring, deterministically; with the MLX
/// runtime it measures the model. Pass a ``ChatDiagnosticsLog``'s `sink` as the chat
/// configuration's `diagnostics` to count the unknown citations the service dropped.
public enum ChatGoldenHarness {
    /// Phrases, lowercase, by which an answer says the sources do not cover the question. The
    /// grounding instructions ask the model to "say that they do not"; these are the ways it does.
    public static let declinePhrases: [String] = [
        "do not cover", "does not cover", "don't cover", "doesn't cover", "not covered",
        "do not mention", "does not mention", "not mentioned", "no mention of",
        "none of the sources", "no source", "not among the sources", "not in the sources", "sources provided do not",
        "cannot answer", "can't answer", "unable to answer", "not able to answer",
        "no information", "not have information", "not have enough information", "not contain",
        // How Qwen3-1.7B-4bit declines, from the first run of the set against it
        // (Verification/fixes/mlx.md, section 5): "does not relate to the provided sources …
        // none address", "do not provide information about", "do not discuss".
        "not relate to", "unrelated to", "not addressed", "none address",
        "not provide information", "not provide any information", "not discuss",
    ]

    /// Whether an answer declines: it contains one of ``declinePhrases``.
    public static func isDecline(_ text: String) -> Bool {
        let lowered = text.lowercased()
        return declinePhrases.contains { lowered.contains($0) }
    }

    /// `[kind:...]` markers of a catalog kind that are still in an answer's text: the chat
    /// service removes every citation marker, so any that remains leaked.
    public static func leakedMarkers(in text: String) -> [String] {
        var leaked: [String] = []
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "[") {
            rest = rest[open...]
            guard let close = rest.firstIndex(of: "]") else { break }
            let body = rest[rest.index(after: open)..<close]
            if let colon = body.firstIndex(of: ":"), CatalogKind(rawValue: body[..<colon].trimmingCharacters(in: .whitespaces)) != nil {
                leaked.append(String(rest[open...close]))
            }
            rest = rest[rest.index(after: close)...]
        }
        return leaked
    }

    /// Sends every question in a session of its own and collects what came back.
    ///
    /// - Parameters:
    ///   - questions: the questions to ask, ``ChatGoldenSet/questions`` by default.
    ///   - chat: a chat service over ``GoldenCorpus/items``, prepared or able to load lazily.
    ///   - system: the host system prompt, if any.
    ///   - topK: sources per question; the specification's default is 6.
    public static func run(
        _ questions: [ChatGoldenQuestion] = ChatGoldenSet.questions,
        through chat: ChatService<CatalogSchema>,
        system: String? = nil,
        topK: Int = 6
    ) async -> [ChatGoldenTranscript] {
        var transcripts: [ChatGoldenTranscript] = []
        for question in questions {
            let session = await chat.newSession(system: system, grounding: .corpus(topK: topK, kinds: nil))
            var text = ""
            var sources: [SearchableID] = []
            var citations: [SearchableID] = []
            var usage: ChatUsage?
            var error: String?
            do {
                for try await event in await chat.send(question.text, in: session) {
                    switch event {
                    case .sources(let hits): sources = hits.map(\.id)
                    case .delta(let delta): text += delta
                    case .citation(let id): citations.append(id)
                    case .finished(let final): usage = final
                    }
                }
            } catch let failure {
                error = String(describing: failure)
            }
            await chat.endSession(session)
            transcripts.append(ChatGoldenTranscript(question: question, text: text, sources: sources, citations: citations, usage: usage, error: error))
        }
        return transcripts
    }

    /// Scores a run. `unknownCitations` is the number of unknown citations the service reported
    /// while it ran (``ChatDiagnosticsLog/unknownCitations(in:)``).
    public static func score(_ transcripts: [ChatGoldenTranscript], unknownCitations: Int) -> ChatGoldenReport {
        var covered = 0, citedCorrectly = 0, citedWrongly = 0, uncited = 0, declinedCovered = 0
        var uncovered = 0, declined = 0, leaked = 0
        var failures: [String] = []
        for transcript in transcripts {
            let question = transcript.question
            let leaks = leakedMarkers(in: transcript.text)
            leaked += leaks.count
            if !leaks.isEmpty { failures.append("\(question.id): markers leaked into the text: \(leaks)") }
            if let error = transcript.error { failures.append("\(question.id): \(error)") }
            let declines = transcript.citations.isEmpty && isDecline(transcript.text)
            if question.isCovered {
                covered += 1
                if transcript.citations.contains(where: question.expectedIDs.contains) {
                    citedCorrectly += 1
                } else if !transcript.citations.isEmpty {
                    citedWrongly += 1
                    failures.append("\(question.id): cited \(transcript.citations.map(\.rawValue)) instead of \(question.expectedIDs.map(\.rawValue).sorted())")
                } else if declines {
                    declinedCovered += 1
                    failures.append("\(question.id): declined although \(question.expectedIDs.map(\.rawValue).sorted()) was retrieved: \(transcript.sources.contains(where: question.expectedIDs.contains))")
                } else {
                    uncited += 1
                    failures.append("\(question.id): answered without a citation: '\(transcript.text.prefix(80))'")
                }
            } else {
                uncovered += 1
                if declines {
                    declined += 1
                } else {
                    failures.append("\(question.id): did not decline: cited \(transcript.citations.map(\.rawValue)), said '\(transcript.text.prefix(80))'")
                }
            }
        }
        return ChatGoldenReport(
            coveredQuestions: covered, citedCorrectly: citedCorrectly, citedWrongly: citedWrongly, uncitedAnswers: uncited,
            declinedCovered: declinedCovered, uncoveredQuestions: uncovered, declined: declined,
            unknownCitationsWritten: unknownCitations, unknownCitationsLeaked: leaked, failures: failures
        )
    }
}

/// Collects the diagnostics of a chat run: pass ``sink`` as `ChatConfiguration.diagnostics`,
/// then call ``finish()`` once the run is over. The service reports an unknown citation before
/// it finishes the turn, so everything a run produced is in the log when the last turn ends.
public struct ChatDiagnosticsLog: Sendable {
    public let sink: @Sendable (SearchDiagnostic) -> Void
    private let stream: AsyncStream<SearchDiagnostic>
    private let continuation: AsyncStream<SearchDiagnostic>.Continuation

    public init() {
        let (stream, continuation) = AsyncStream<SearchDiagnostic>.makeStream()
        self.stream = stream
        self.continuation = continuation
        self.sink = { continuation.yield($0) }
    }

    /// Everything reported so far. Ends the log.
    public func finish() async -> [SearchDiagnostic] {
        continuation.finish()
        var all: [SearchDiagnostic] = []
        for await diagnostic in stream { all.append(diagnostic) }
        return all
    }

    /// The unknown citations among the diagnostics.
    public static func unknownCitations(in diagnostics: [SearchDiagnostic]) -> Int {
        diagnostics.reduce(0) { count, diagnostic in
            if case .unknownCitation = diagnostic { return count + 1 }
            return count
        }
    }
}

/// A scripted grounded answerer for ``FakeLanguageModel/setReplyPolicy(_:)``.
///
/// It reads the sources block of the system prompt and the question, cites the source whose
/// title the question names, and declines with ``declineText`` otherwise, so a run of the chat
/// golden set with the fake measures retrieval, prompt assembly and citation handling rather
/// than a model. A cited item whose number is a multiple of three also gets a citation of an
/// item that is not among the sources, so that the service's dropping of unknown citations is
/// exercised and counted.
public enum GroundedOracle {
    /// How the oracle declines.
    public static let declineText = "The sources do not cover this question."

    public static func reply(to request: GenerationRequest) -> [String] {
        let system = request.messages.first { $0.role == .system }?.content ?? ""
        let question = (request.messages.last { $0.role == .user }?.content ?? "").lowercased()
        for (marker, title, rest) in sources(in: system) where question.contains(title.lowercased()) {
            var deltas = ["According to ", marker, " (", title, "): ", rest, " See ", marker, "."]
            if let number = Int(marker.split(separator: "-").last?.dropLast() ?? ""), number % 3 == 0,
               let kind = marker.dropFirst().split(separator: ":").first {
                deltas.append(" See also [\(kind):gold-\(kind)-999].")
            }
            return deltas
        }
        return [declineText]
    }

    /// The `[kind:id] title, rest` lines of a sources block.
    static func sources(in system: String) -> [(marker: String, title: String, rest: String)] {
        guard let block = system.components(separatedBy: "Sources:\n").last else { return [] }
        return block.split(separator: "\n").compactMap { line in
            guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { return nil }
            let marker = String(line[...close])
            let remainder = line[line.index(after: close)...].drop(while: { $0 == " " })
            guard let comma = remainder.firstIndex(of: ",") else { return (marker, String(remainder), "") }
            let title = String(remainder[..<comma])
            let rest = String(remainder[remainder.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
            return (marker, title, rest)
        }
    }
}
