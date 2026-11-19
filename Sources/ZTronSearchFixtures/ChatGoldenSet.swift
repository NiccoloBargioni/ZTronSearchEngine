import Foundation
import ZTronSearchEngine

/// One question of the chat golden set (specification section 15.6, "Grounded answers").
public struct ChatGoldenQuestion: Sendable, Hashable, Identifiable {
    /// `covered-001` to `covered-080`, `uncovered-001` to `uncovered-020`.
    public let id: String
    /// The question, in English.
    public let text: String
    /// The golden items a grounded answer must cite one of. Empty when the corpus does not cover
    /// the question: the answer must then decline.
    public let expectedIDs: Set<SearchableID>
    /// The kind of the item the question was derived from; `nil` for an uncovered question.
    public let kind: CatalogKind?
    /// How the question was phrased, for slicing a report: `show`, `points`, `bring`, ...
    public let variant: String

    /// `true` when the corpus holds an item that answers the question.
    public var isCovered: Bool { !expectedIDs.isEmpty }
}

/// The chat golden set: 100 questions over ``GoldenCorpus`` (specification section 15.6).
///
/// 80 questions are covered: each names the English title of one golden item, 16 per kind, and
/// a grounded answer must cite that item. 20 questions are not covered: they ask about things
/// no item of the corpus is about, and a grounded answer must decline. The set is curated and
/// deterministic, with no seed to pass; ``validate()`` checks its shape.
///
/// The targets, measured by ``ChatGoldenHarness``: at least 90% of covered questions cite a
/// correct source, 100% of unknown citations are dropped from the text, and at least 80% of
/// uncovered questions are declined.
public enum ChatGoldenSet {
    /// Questions in the set.
    public static let questionCount = 100
    /// Questions a golden item answers.
    public static let coveredCount = 80
    /// Questions no golden item answers.
    public static let uncoveredCount = 20
    /// Covered questions per kind.
    public static let perKind = 16
    /// The locale the engine is built with for every question.
    public static let locale = "en"

    /// The hundred questions: covered first, by kind, then the uncovered ones.
    public static let questions: [ChatGoldenQuestion] = build()

    /// The questions a golden item answers.
    public static var covered: [ChatGoldenQuestion] { questions.filter(\.isCovered) }
    /// The questions no golden item answers.
    public static var uncovered: [ChatGoldenQuestion] { questions.filter { !$0.isCovered } }

    /// The targets of specification section 15.6, as fractions.
    public struct Targets: Sendable, Hashable {
        /// Covered questions whose answer cites a correct source.
        public var citationAccuracy: Double
        /// Unknown citations that were dropped from the text.
        public var unknownCitationsDropped: Double
        /// Uncovered questions whose answer declines.
        public var declineRate: Double

        public init(citationAccuracy: Double, unknownCitationsDropped: Double, declineRate: Double) {
            self.citationAccuracy = citationAccuracy
            self.unknownCitationsDropped = unknownCitationsDropped
            self.declineRate = declineRate
        }

        /// "At least 90% cite a correct source; 100% of unknown citations dropped; at least 80%
        /// decline when the sources do not cover the question."
        public static let specification = Targets(citationAccuracy: 0.90, unknownCitationsDropped: 1.0, declineRate: 0.80)
    }

    /// Checks the set and returns one line per problem: wrong counts, duplicate ids or texts,
    /// expected ids that are not golden, covered questions that do not name their item's title,
    /// and uncovered questions that mention a concept of the lexicon.
    public static func validate() -> [String] {
        var problems: [String] = []
        if questions.count != questionCount { problems.append("\(questions.count) questions; \(questionCount) are required") }
        if covered.count != coveredCount { problems.append("\(covered.count) covered questions; \(coveredCount) are required") }
        if uncovered.count != uncoveredCount { problems.append("\(uncovered.count) uncovered questions; \(uncoveredCount) are required") }
        if Set(questions.map(\.id)).count != questions.count { problems.append("duplicate ids") }
        if Set(questions.map(\.text)).count != questions.count { problems.append("duplicate questions") }
        for kind in CatalogKind.allCases {
            let ofKind = covered.filter { $0.kind == kind }.count
            if ofKind != perKind { problems.append("\(kind.rawValue): \(ofKind) covered questions; \(perKind) are required") }
        }
        for question in covered {
            for id in question.expectedIDs {
                guard let entry = GoldenCorpus.entry(for: id) else {
                    problems.append("\(question.id): expected id \(id.rawValue) is not a golden item")
                    continue
                }
                if entry.kind != question.kind { problems.append("\(question.id): kind \(entry.kind.rawValue) differs from the item's") }
                if !question.text.contains(entry.title) { problems.append("\(question.id): does not name the title '\(entry.title)'") }
            }
        }
        for question in uncovered {
            if question.kind != nil { problems.append("\(question.id): an uncovered question has a kind") }
            let mentioned = FixtureLexicon.conceptIDs(in: question.text)
            if !mentioned.isEmpty {
                let lemmas = mentioned.map { FixtureLexicon.concept($0).lemma }
                problems.append("\(question.id): mentions lexicon concepts \(lemmas); the corpus might cover it")
            }
        }
        return problems
    }

    // MARK: Building

    /// Two phrasings per kind, alternating; `%@` is the item's English title.
    static let templates: [CatalogKind: [(variant: String, format: String)]] = [
        .map: [("show", "What does the %@ map show?"), ("points", "Which notable points are marked on the %@?")],
        .tip: [("bring", "What should I bring according to the %@ tip?"), ("advice", "Any practical advice from the %@?")],
        .tool: [("supports", "What does the %@ tool support?"), ("category", "Which category is the %@ utility in?")],
        .game: [("campaign", "What is the %@ campaign about?"), ("setting", "Where is the %@ game set?")],
        .image: [("shows", "What does the %@ picture show?"), ("exists", "Is there an image titled %@?")],
    ]

    /// Questions about things the lexicon has no concept for: cooking, travel paperwork, science
    /// facts, personal finance. Nothing in the corpus is about any of them.
    static let uncoveredTexts: [String] = [
        "How do I renew my passport online?",
        "What is the boiling temperature of water at high altitude?",
        "Can you convert three miles into kilometers?",
        "How many ounces are there in a pound?",
        "How long should I boil an egg for a soft yolk?",
        "Which time zone is Lisbon in during summer?",
        "How do I file my income taxes electronically?",
        "Which vaccines do I need before traveling to Brazil?",
        "How do I convert Celsius to Fahrenheit?",
        "How many moons does Jupiter have?",
        "How do I change a flat tire on a bicycle?",
        "What is the plural of octopus?",
        "How much caffeine is in a double espresso?",
        "Which wine goes with grilled salmon?",
        "How do I knit a scarf?",
        "What is compound interest and how is it calculated?",
        "How tall is Kilimanjaro in meters?",
        "When was the printing press invented?",
        "What causes the northern lights?",
        "Which blood type is the universal donor?",
    ]

    private static func build() -> [ChatGoldenQuestion] {
        var questions: [ChatGoldenQuestion] = []
        var number = 0
        for kind in CatalogKind.allCases {
            let entries = GoldenCorpus.entries(of: kind)
            let phrasings = templates[kind] ?? []
            // Spread over the kind's items: localized, partly localized and base-only ones alike.
            let step = max(1, entries.count / perKind)
            for slot in 0..<perKind {
                let entry = entries[min(slot * step, entries.count - 1)]
                let phrasing = phrasings[slot % phrasings.count]
                number += 1
                questions.append(ChatGoldenQuestion(
                    id: "covered-" + Self.padded(number),
                    text: phrasing.format.replacingOccurrences(of: "%@", with: entry.title),
                    expectedIDs: [entry.id],
                    kind: kind,
                    variant: phrasing.variant
                ))
            }
        }
        for (index, text) in uncoveredTexts.enumerated() {
            questions.append(ChatGoldenQuestion(
                id: "uncovered-" + Self.padded(index + 1), text: text, expectedIDs: [], kind: nil, variant: "uncovered"
            ))
        }
        return questions
    }

    private static func padded(_ number: Int) -> String {
        let digits = String(number)
        return String(repeating: "0", count: max(0, 3 - digits.count)) + digits
    }
}
