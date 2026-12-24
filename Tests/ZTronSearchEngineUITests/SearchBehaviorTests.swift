import Combine
import SwiftUI
import XCTest
import ZTronSearchEngine
import ZTronSearchFixtures
@testable import ZTronSearchEngineUI

/// The chainable behavior (`zTronSearchBehavior`, `zTronSearchable`): its rules as values, and
/// the chain on a plain `TextField` and on a `.searchable` list hosted in a real window.
@MainActor
final class SearchBehaviorTests: XCTestCase {
    typealias Rules = ZTronSearchBehaviorRules

    // MARK: Rules

    func testAChangeIsTheOneRangeThatDiffers() {
        let typed = Rules.change(from: "harbor", to: "harbors")
        XCTAssertEqual(typed.text[typed.range], "")
        XCTAssertEqual(typed.replacement, "s")
        XCTAssertEqual(typed.proposedText, "harbors")

        let deleted = Rules.change(from: "harbor", to: "habor")
        XCTAssertEqual(deleted.text[deleted.range], "r")
        XCTAssertEqual(deleted.replacement, "")

        let replaced = Rules.change(from: "frozen harbor", to: "frozen lantern")
        XCTAssertEqual(replaced.proposedText, "frozen lantern")
        XCTAssertEqual(replaced.text[replaced.range], "harbor")

        let doubled = Rules.change(from: "aa", to: "aaa")
        XCTAssertEqual(doubled.proposedText, "aaa", "a repeated character is one insertion")
    }

    func testThePolicySeesTheChangeAndSilenceIsConsent() {
        XCTAssertTrue(Rules.accepts(from: "a", to: "ab", policy: nil))
        XCTAssertFalse(Rules.accepts(from: "a", to: "a1", policy: { !$0.replacement.contains(where: \.isNumber) }))
        XCTAssertTrue(Rules.accepts(from: "a", to: "ab", policy: { !$0.replacement.contains(where: \.isNumber) }))
        XCTAssertTrue(Rules.accepts(from: "a", to: "a", policy: { _ in false }), "no change is never denied")
    }

    func testConversionAppendsTheTokenAndClearsTheText() {
        let rule: (String) -> CatalogToken? = { $0.hasSuffix(" ") ? CatalogToken(kind: .phrase(String($0.dropLast())), text: String($0.dropLast())) : nil }
        let maps = CatalogToken(kind: .kind(.map), text: "Maps")
        XCTAssertNil(Rules.converted(text: "map", tokens: [maps], rule: rule))
        XCTAssertNil(Rules.converted(text: "", tokens: [maps], rule: { _ in maps }), "no text, nothing to convert")
        XCTAssertNil(Rules.converted(text: "map ", tokens: [maps], rule: nil))
        let converted = Rules.converted(text: "map ", tokens: [maps], rule: rule)
        XCTAssertEqual(converted?.text, "")
        XCTAssertEqual(converted?.tokens.map(\.text), ["Maps", "map"])
    }

    func testDeletionIsPutBackWhenPolicyOrVetoKeepsTheToken() {
        let maps = CatalogToken(kind: .kind(.map), text: "Maps")
        let tips = CatalogToken(kind: .kind(.tip), text: "Tips")
        XCTAssertEqual(Rules.deletion(from: [maps, tips], to: [maps], policy: .enabled, veto: nil), [maps])
        XCTAssertEqual(Rules.deletion(from: [maps, tips], to: [maps], policy: .disabled, veto: nil), [maps, tips])
        XCTAssertEqual(Rules.deletion(from: [maps, tips], to: [maps], policy: .enabled, veto: { $0.text != "Tips" }), [maps, tips])
        XCTAssertEqual(Rules.deletion(from: [maps, tips], to: [tips], policy: .enabled, veto: { $0.text != "Tips" }), [tips])
        XCTAssertEqual(Rules.deletion(from: [maps], to: [maps, tips], policy: .disabled, veto: nil), [maps, tips], "insertions stand")
        // The veto is per token: a clear that removes both keeps only the one it vetoes.
        XCTAssertEqual(Rules.deletion(from: [maps, tips], to: [], policy: .enabled, veto: { $0.text != "Tips" }), [tips])
        XCTAssertEqual(Rules.deletion(from: [maps, tips], to: [], policy: .disabled, veto: nil), [maps, tips])
        XCTAssertEqual(Rules.deletion(from: [maps, tips], to: [], policy: .enabled, veto: nil), [])
    }

    func testBackspaceOnEmptyTextTakesTheLastToken() {
        let maps = CatalogToken(kind: .kind(.map), text: "Maps")
        let tips = CatalogToken(kind: .kind(.tip), text: "Tips")
        XCTAssertEqual(Rules.backspace(text: "", tokens: [maps, tips], policy: .enabled, veto: nil), [maps])
        XCTAssertNil(Rules.backspace(text: "h", tokens: [maps, tips], policy: .enabled, veto: nil), "text before the caret goes first")
        XCTAssertNil(Rules.backspace(text: "", tokens: [CatalogToken](), policy: .enabled, veto: nil))
        XCTAssertNil(Rules.backspace(text: "", tokens: [maps, tips], policy: .disabled, veto: nil))
        XCTAssertNil(Rules.backspace(text: "", tokens: [maps, tips], policy: .enabled, veto: { _ in false }))
    }

    // MARK: The chain, hosted

    @MainActor final class QueryLog {
        var texts: [String] = []
    }

    final class State: ObservableObject {
        @Published var text = ""
        @Published var tokens: [CatalogToken] = []
    }

    /// A plain SwiftUI `TextField` given the field's behavior.
    struct TextFieldScreen: View {
        @ObservedObject var state: State
        let results: CatalogResults
        let suggestions: ZTronSuggestionsModel<CatalogSchema>
        var denyDigits = false
        var submitted: () -> Void = {}

        var body: some View {
            TextField("Search", text: $state.text)
                .zTronSearchBehavior(results, text: $state.text)
                .tokens($state.tokens)
                .textToToken { text in
                    text.hasSuffix(" ") ? CatalogToken(kind: .phrase(String(text.dropLast())), text: String(text.dropLast())) : nil
                }
                .textInputPolicy { change in !denyDigits || !change.replacement.contains(where: \.isNumber) }
                .suggestions(suggestions)
                .onSubmit(submitted)
        }
    }

    /// A list with a search bar that has the field's behavior.
    struct SearchableScreen: View {
        @ObservedObject var state: State
        @ObservedObject var results: CatalogResults

        var body: some View {
            NavigationStackShim {
                List(results.hits) { hit in Text(hit.id.rawValue) }
                    .zTronSearchable(results, text: $state.text, tokens: $state.tokens, prompt: Text("Search"))
                    .tokenDeletion(.disabled)
            }
        }
    }

    func testATextFieldDrivesTheResultsAndConvertsTextToTokens() async {
        let service = await UIFixtures.service()
        let results = CatalogResults(service: service)
        let suggestions = ZTronSuggestionsModel<CatalogSchema>(service: service, debounce: 0)
        let state = State()
        let host = HostedView(TextFieldScreen(state: state, results: results, suggestions: suggestions))
        defer { host.close() }
        await settle()

        state.text = "harbor"
        let searched = await eventually { results.query.text == "harbor" && results.hits.count == 2 && !results.isLoading }
        XCTAssertTrue(searched, "the results follow the TextField's text")
        let suggested = await eventually { !suggestions.suggestions.isEmpty }
        XCTAssertTrue(suggested, "the suggestions follow it too")

        state.text = "harbor "
        let converted = await eventually { state.tokens.map(\.text) == ["harbor"] && state.text.isEmpty }
        XCTAssertTrue(converted, "the text-to-token rule ran on the change: tokens \(state.tokens.map(\.text)), text \(state.text)")
        let requeried = await eventually { results.query.text.isEmpty && results.query.phrases == ["harbor"] }
        XCTAssertTrue(requeried, "the token narrows the query: \(results.query)")
    }

    func testATextFieldRevertsAChangeThePolicyDenies() async {
        let service = await UIFixtures.service()
        let results = CatalogResults(service: service)
        let state = State()
        let host = HostedView(TextFieldScreen(
            state: state, results: results, suggestions: ZTronSuggestionsModel(service: service), denyDigits: true
        ))
        defer { host.close() }
        await settle()

        state.text = "map"
        _ = await eventually { results.query.text == "map" }
        // Every query a search starts with: `start` sets the query before it publishes.
        let queried = QueryLog()
        let watch = results.objectWillChange.sink { [results] _ in
            MainActor.assumeIsolated { queried.texts.append(results.query.text) }
        }
        defer { watch.cancel() }
        state.text = "map1"
        let reverted = await eventually { state.text == "map" }
        XCTAssertTrue(reverted, "the denied change was reverted: \(state.text)")
        await settle(0.1)
        XCTAssertEqual(results.query.text, "map", "a denied change never reached the results")
        XCTAssertFalse(queried.texts.contains("map1"), "not even for one update: \(queried.texts)")

        state.text = "maps"
        let accepted = await eventually { results.query.text == "maps" }
        XCTAssertTrue(accepted)
    }

    func testASearchableListShowsTheResultsAndKeepsTokensThePolicyKeeps() async throws {
        let results = CatalogResults(service: await UIFixtures.service())
        let state = State()
        let host = HostedView(SearchableScreen(state: state, results: results))
        defer { host.close() }
        await settle()

        let maps = CatalogToken(kind: .kind(.tip), text: "Tips")
        state.tokens = [maps]
        state.text = "harbor"
        let searched = await eventually { results.query.text == "harbor" && results.query.kinds == [.tip] }
        XCTAssertTrue(searched, "the search bar's text and tokens drive the results")

        // The host's own write stands, whatever the deletion policy: the policy is for the
        // deletions the user makes in the search bar (`Rules.deletion`, above).
        state.tokens = []
        await settle(0.1)
        XCTAssertEqual(state.tokens, [], "a token the host removes is gone")
        let requeried = await eventually { (results.query.kinds ?? []).isEmpty && results.query.text == "harbor" }
        XCTAssertTrue(requeried, "and the results follow: \(results.query)")
    }
}

/// `NavigationStack` where it exists, `NavigationView` before: `.searchable` needs one.
private struct NavigationStackShim<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if #available(iOS 16.0, macOS 13.0, *) {
            NavigationStack { content }
        } else {
            NavigationView { content }
        }
    }
}
