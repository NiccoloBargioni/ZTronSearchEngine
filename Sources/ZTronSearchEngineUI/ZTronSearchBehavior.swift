import SwiftUI
import ZTronSearchEngine

// The search field's behavior, attached to a text input the host already has: a SwiftUI
// `TextField`, or the search bar `.searchable` puts on a `List` (or any other view).
//
//     TextField("Search", text: $text)
//         .zTronSearchBehavior(results, text: $text)
//         .tokens($tokens)
//         .textToToken { $0.hasPrefix("#") ? ZTronSearchToken(kind: .phrase(String($0.dropFirst())), text: $0) : nil }
//         .suggestions(suggestions)
//         .submitsSearch()
//
//     List(results.hits) { Row($0) }
//         .zTronSearchable(results, text: $text, prompt: Text("Search"))
//         .tokens($tokens)
//         .suggestions(suggestions)
//
// Each call returns the same chain with one more option set, so the options read in any order
// and the chain is itself a view. Like the attachment modifiers it wires and never owns: the
// models and the bindings are the host's; the only state it keeps is what an input that is
// not `ZTronSearchField` cannot tell it (the text it last accepted, whether it has focus).
//
// What carries over from `ZTronSearchField`, and where the host's input sets the limit:
//
// | Behavior | `TextField` | `.searchable` |
// |---|---|---|
// | Results and pagination follow text and tokens, `isZTronSearching` | yes | yes |
// | Tokens shown in the input | no (the host shows them) | iOS 16 and later, as system tokens |
// | `textToToken`, on every change and on submit | yes | yes |
// | Suggestions driven by the text | yes (the host presents them) | yes; presented as search suggestions from iOS 16 |
// | `textInputPolicy` (a denied change is reverted) | yes | yes |
// | Token deletion policy and veto | backspace on empty text deletes the last token, hardware keyboard, iOS 17 and later | the system deletes, a vetoed deletion is put back |
// | `onEditingChanged` | yes, when the chain is applied to the `TextField` itself | iOS 17 and later |
// | Submit runs the semantic and rerank phases | `submitsSearch()` | `submitsSearch()` |

/// The search field's behavior on a host's own text input; see `zTronSearchBehavior` and
/// `zTronSearchable`. A value: every option returns a copy with that option set.
public struct ZTronSearchBehavior<Content: View, Schema: SearchSchema>: View {
    typealias Host = ZTronSearchBehaviorHost

    let content: Content
    let host: Host
    let results: ZTronSearchResultsModel<Schema>
    let text: Binding<String>
    var tokens: Binding<[ZTronSearchToken<Schema>]>?
    var options = ZTronSearchBehaviorOptions<Schema>()

    init(content: Content, host: Host, results: ZTronSearchResultsModel<Schema>, text: Binding<String>, tokens: Binding<[ZTronSearchToken<Schema>]>?) {
        self.content = content
        self.host = host
        self.results = results
        self.text = text
        self.tokens = tokens
    }

    public var body: some View {
        content.modifier(
            ZTronSearchBehaviorModifier(host: host, results: results, text: text, tokens: tokens, options: options)
        )
    }

    private func with(_ change: (inout Self) -> Void) -> Self {
        var copy = self
        change(&copy)
        return copy
    }

    // MARK: Options

    /// The tokens: they narrow the query as the field's do, and under `.searchable` the
    /// search bar shows them (iOS 16 and later).
    public func tokens(_ tokens: Binding<[ZTronSearchToken<Schema>]>) -> Self {
        with { $0.tokens = tokens }
    }

    /// Converts the typed text into a token, as `ZTronSearchField.textToToken`: asked on every
    /// change of the text and on submit; a token it returns is appended and the text cleared.
    /// Needs `tokens(_:)`; without a tokens binding there is nowhere to put the token.
    public func textToToken(_ rule: @escaping (String) -> ZTronSearchToken<Schema>?) -> Self {
        with { $0.options.textToToken = rule }
    }

    /// Drives `suggestions` from the text and injects it. Under `.searchable` the suggestions
    /// are also presented, each completing the text it proposes; a `TextField` host presents
    /// them itself (the model is in the environment).
    public func suggestions(_ suggestions: ZTronSuggestionsModel<Schema>) -> Self {
        with { $0.options.suggestions = suggestions }
    }

    /// Whether the return key (the search key) runs the semantic and rerank phases right away,
    /// as `ZTronSearchResultsModel.submit()`. Off by default: the results follow the text anyway.
    public func submitsSearch(_ submits: Bool = true) -> Self {
        with { $0.options.submitsSearch = submits }
    }

    /// Runs after a submit, once a `textToToken` conversion and `submitsSearch` have.
    public func onSubmit(_ action: @escaping () -> Void) -> Self {
        with { $0.options.onSubmit.append(action) }
    }

    /// `textField(_:shouldChangeCharactersIn:replacementString:)`: a denied change is reverted
    /// to the text last accepted, and never reaches the results. Under `.searchable` it applies
    /// to what the user types in the search bar; text the host sets is adopted as it is. On a
    /// `TextField` host the input writes the host's binding itself, so the chain cannot tell
    /// typing from the host's own writes, and checks (and converts) both.
    public func textInputPolicy(_ policy: @escaping (ZTronTextChange) -> Bool) -> Self {
        with { $0.options.textInputPolicy = policy }
    }

    /// `.enabled` (default) or `.disabled`.
    public func tokenDeletion(_ policy: ZTronTokenDeletionPolicy) -> Self {
        with { $0.options.tokenDeletion = policy }
    }

    /// A per-token veto on deletion: `false` keeps the token. It, and `tokenDeletion`, apply
    /// to the deletions the user makes (the delete key on a `TextField` host, the search bar
    /// under `.searchable`, whose clear button and Cancel count as deletions there); tokens the
    /// host removes through the binding are gone.
    public func onTokenDelete(_ action: @escaping (ZTronSearchToken<Schema>) -> Bool) -> Self {
        with { $0.options.onTokenDelete = action }
    }

    /// `textFieldDidBeginEditing` and `textFieldDidEndEditing`. On a `TextField` host the chain
    /// must be applied to the `TextField` itself (it binds the input's focus) and reports that
    /// focus state: on iPadOS 17 SwiftUI can drop it while UIKit goes on editing (a hardware
    /// keyboard that goes away mid-edit), and the chain then reports `false` mid-edit, where
    /// `ZTronSearchField` takes the end from UIKit (`ZTronInputFocus`). Inferred from the field's
    /// traces; the chain was not run on that path. Under `.searchable` it follows the search
    /// bar's presentation, from iOS 17.
    public func onEditingChanged(_ action: @escaping (Bool) -> Void) -> Self {
        with { $0.options.onEditingChanged.append(action) }
    }
}

/// Where the chain's text input is.
enum ZTronSearchBehaviorHost {
    /// The content is, or holds, the host's text input.
    case textField
    /// The chain puts a search bar on the content.
    case searchable(placement: SearchFieldPlacement, prompt: Text?)
}

/// Everything the chain's options set.
struct ZTronSearchBehaviorOptions<Schema: SearchSchema> {
    var textToToken: ((String) -> ZTronSearchToken<Schema>?)?
    var suggestions: ZTronSuggestionsModel<Schema>?
    var submitsSearch = false
    var onSubmit: [() -> Void] = []
    var textInputPolicy: ((ZTronTextChange) -> Bool)?
    var tokenDeletion: ZTronTokenDeletionPolicy = .enabled
    var onTokenDelete: ((ZTronSearchToken<Schema>) -> Bool)?
    var onEditingChanged: [(Bool) -> Void] = []
}

public extension View {
    /// Gives a text input the behavior of `ZTronSearchField`: the results follow `text` (and
    /// the tokens, once `tokens(_:)` names them), and the chain's options add text-to-token
    /// conversion, suggestions, policies and submit. Apply it to the `TextField` itself, or to
    /// a view that holds it when `onEditingChanged` is not used.
    func zTronSearchBehavior<Schema: SearchSchema>(
        _ results: ZTronSearchResultsModel<Schema>,
        text: Binding<String>,
        tokens: Binding<[ZTronSearchToken<Schema>]>? = nil
    ) -> ZTronSearchBehavior<Self, Schema> {
        ZTronSearchBehavior(content: self, host: .textField, results: results, text: text, tokens: tokens)
    }

    /// Puts a search bar on this view (`.searchable`) with the behavior of `ZTronSearchField`:
    /// the results follow its text and tokens, which it shows as system tokens from iOS 16.
    func zTronSearchable<Schema: SearchSchema>(
        _ results: ZTronSearchResultsModel<Schema>,
        text: Binding<String>,
        tokens: Binding<[ZTronSearchToken<Schema>]>? = nil,
        placement: SearchFieldPlacement = .automatic,
        prompt: Text? = nil
    ) -> ZTronSearchBehavior<Self, Schema> {
        ZTronSearchBehavior(content: self, host: .searchable(placement: placement, prompt: prompt), results: results, text: text, tokens: tokens)
    }
}

// MARK: - The rules, as values

/// What the chain does with one change of the bindings, decided without rendering anything.
enum ZTronSearchBehaviorRules {
    /// The change from `old` to `new` as the field's policy sees it: the one range of `old`
    /// that differs, and what replaces it.
    static func change(from old: String, to new: String) -> ZTronTextChange {
        let prefix = zip(old, new).prefix { $0 == $1 }.count
        let suffix = zip(old.dropFirst(prefix).reversed(), new.dropFirst(prefix).reversed()).prefix { $0 == $1 }.count
        let lower = old.index(old.startIndex, offsetBy: prefix)
        let upper = old.index(old.endIndex, offsetBy: -suffix)
        let replacement = new.dropFirst(prefix).dropLast(suffix)
        return ZTronTextChange(text: old, range: lower..<upper, replacement: String(replacement))
    }

    /// Whether a change of the text from `old` to `new` stands under `policy`.
    static func accepts(from old: String, to new: String, policy: ((ZTronTextChange) -> Bool)?) -> Bool {
        guard let policy, old != new else { return true }
        return policy(change(from: old, to: new))
    }

    /// The text-to-token conversion: the token the rule makes of `text`, appended, and the text
    /// cleared; `nil` when there is nothing to convert.
    static func converted<Schema: SearchSchema>(
        text: String, tokens: [ZTronSearchToken<Schema>], rule: ((String) -> ZTronSearchToken<Schema>?)?
    ) -> (text: String, tokens: [ZTronSearchToken<Schema>])? {
        guard !text.isEmpty, let rule, let token = rule(text) else { return nil }
        return ("", tokens + [token])
    }

    /// The tokens after the input removed some from `old`: every removed token the deletion
    /// policy or the veto keeps is put back in its place, one by one as the field decides
    /// (`removeSelectedTokens`): under `.disabled` all of them, otherwise those the veto
    /// answers `false` for. Insertions and reorderings stand.
    static func deletion<Schema: SearchSchema>(
        from old: [ZTronSearchToken<Schema>], to new: [ZTronSearchToken<Schema>],
        policy: ZTronTokenDeletionPolicy, veto: ((ZTronSearchToken<Schema>) -> Bool)?
    ) -> [ZTronSearchToken<Schema>] {
        let present = Set(new.map(\.id))
        let removed = old.filter { !present.contains($0.id) }
        guard !removed.isEmpty else { return new }
        let keep = Set(removed.filter { policy == .disabled || !(veto?($0) ?? true) }.map(\.id))
        guard !keep.isEmpty else { return new }
        // The tokens of `old` that stay, in their order, with what `new` added after them.
        let added = new.filter { token in !old.contains { $0.id == token.id } }
        return old.filter { present.contains($0.id) || keep.contains($0.id) } + added
    }

    /// Backspace on an empty text: the tokens without the last one, when policy and veto allow.
    static func backspace<Schema: SearchSchema>(
        text: String, tokens: [ZTronSearchToken<Schema>],
        policy: ZTronTokenDeletionPolicy, veto: ((ZTronSearchToken<Schema>) -> Bool)?
    ) -> [ZTronSearchToken<Schema>]? {
        guard text.isEmpty, let last = tokens.last, policy == .enabled, veto?(last) ?? true else { return nil }
        return Array(tokens.dropLast())
    }
}

// MARK: - The wiring

private struct ZTronSearchBehaviorModifier<Schema: SearchSchema>: ViewModifier {
    let host: ZTronSearchBehaviorHost
    let results: ZTronSearchResultsModel<Schema>
    let text: Binding<String>
    let tokens: Binding<[ZTronSearchToken<Schema>]>?
    let options: ZTronSearchBehaviorOptions<Schema>

    /// The text the policy last let through: what a denied change goes back to, and what the
    /// results see.
    @State private var accepted: String?
    @State private var isPresented = false
    @FocusState private var isFocused: Bool
    /// Under `.searchable`, what the search bar shows: the bar writes here, and only what the
    /// rules let through goes on to the host's bindings. What the host writes is adopted as
    /// it is, as `ZTronSearchField` adopts it.
    @State private var barText: String
    @State private var barTokens: [ZTronSearchToken<Schema>]
    @State private var acceptedTokens: [ZTronSearchToken<Schema>]

    init(
        host: ZTronSearchBehaviorHost, results: ZTronSearchResultsModel<Schema>, text: Binding<String>,
        tokens: Binding<[ZTronSearchToken<Schema>]>?, options: ZTronSearchBehaviorOptions<Schema>
    ) {
        self.host = host
        self.results = results
        self.text = text
        self.tokens = tokens
        self.options = options
        _barText = State(initialValue: text.wrappedValue)
        _barTokens = State(initialValue: tokens?.wrappedValue ?? [])
        _acceptedTokens = State(initialValue: tokens?.wrappedValue ?? [])
    }

    private var tokenBinding: Binding<[ZTronSearchToken<Schema>]> { tokens ?? .constant([]) }

    /// The text as the rules let it through, for the results: a denied keystroke on a
    /// `TextField` host is in the binding for one update and never reaches them.
    private var acceptedText: Binding<String> {
        // Read when asked, not when the body ran: an `onChange` action of an earlier body
        // (the tokens' change after a conversion) must see the text as it now is.
        let text = text, accepted = $accepted
        return Binding(get: { accepted.wrappedValue ?? text.wrappedValue }, set: { _ in })
    }

    func body(content: Content) -> some View {
        // The value of the text when this body ran: in an `onChange` action, the value from
        // before the change (`onChange` runs the action of the view as it was).
        let before = text.wrappedValue
        return input(content)
            .onAppear { if accepted == nil { accepted = text.wrappedValue } }
            .onChange(of: text.wrappedValue) { hostTextChanged(from: accepted ?? before, to: $0) }
            .onChange(of: tokenBinding.wrappedValue, perform: hostTokensChanged)
            .onChange(of: barText) { barTextChanged(to: $0) }
            .onChange(of: barTokens) { barTokensChanged(to: $0) }
            .zTronSearch(results, text: acceptedText, tokens: tokenBinding)
            .modifier(ZTronBehaviorSuggestions(suggestions: options.suggestions, text: acceptedText, presents: isSearchable))
    }

    private var isSearchable: Bool {
        if case .searchable = host { return true }
        return false
    }

    @ViewBuilder
    private func input(_ content: Content) -> some View {
        switch host {
        case .textField:
            focusTracking(content)
                .onSubmit(submitted)
                .zTronBehaviorDeleteKey { backspace() }
        case .searchable(let placement, let prompt):
            searchable(content, placement: placement, prompt: prompt)
                .onSubmit(of: .search, submitted)
        }
    }

    /// The input's focus is bound only when the host asked to hear of it, so that a host's
    /// own `.focused` binding on the same input is left alone otherwise.
    @ViewBuilder
    private func focusTracking(_ content: Content) -> some View {
        if options.onEditingChanged.isEmpty {
            content
        } else {
            content
                .focused($isFocused)
                .onChange(of: isFocused) { focused in options.onEditingChanged.forEach { $0(focused) } }
        }
    }

    @ViewBuilder
    private func searchable(_ content: Content, placement: SearchFieldPlacement, prompt: Text?) -> some View {
        if #available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *) {
            content
                .searchable(text: $barText, tokens: $barTokens, isPresented: $isPresented, placement: placement, prompt: prompt) { token in
                    ZTronBehaviorTokenLabel(token: token)
                }
                .onChange(of: isPresented) { presented in options.onEditingChanged.forEach { $0(presented) } }
        } else if #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) {
            content.searchable(text: $barText, tokens: $barTokens, placement: placement, prompt: prompt) { token in
                ZTronBehaviorTokenLabel(token: token)
            }
        } else {
            content.searchable(text: $barText, placement: placement, prompt: prompt)
        }
    }

    // MARK: Acting on input

    /// The host's text binding changed. On a `TextField` host that is the user typing (the
    /// host's own input writes the binding, and the chain cannot tell its writes from the
    /// host's): the change goes through the policy and the conversion. Under `.searchable` the
    /// bar writes `barText` instead, so a change here is the host's, or the chain's own
    /// write of what it accepted: adopted, and shown in the bar.
    private func hostTextChanged(from old: String, to new: String) {
        guard isSearchable else { return textChanged(from: old, to: new) }
        accepted = new
        if barText != new { barText = new }
    }

    private func hostTokensChanged(to new: [ZTronSearchToken<Schema>]) {
        guard isSearchable else { return }
        acceptedTokens = new
        if barTokens != new { barTokens = new }
    }

    /// The search bar's text changed: the user's, through the policy and the conversion.
    private func barTextChanged(to new: String) {
        guard isSearchable, new != (accepted ?? text.wrappedValue) else { return }
        textChanged(from: accepted ?? text.wrappedValue, to: new)
    }

    /// The search bar's tokens changed: the system deleted some (the only change it makes);
    /// the deletion policy and the veto put back what they keep.
    private func barTokensChanged(to new: [ZTronSearchToken<Schema>]) {
        guard isSearchable, let tokens, new != acceptedTokens else { return }
        let next = ZTronSearchBehaviorRules.deletion(from: acceptedTokens, to: new, policy: options.tokenDeletion, veto: options.onTokenDelete)
        acceptedTokens = next
        if barTokens != next { barTokens = next }
        if tokens.wrappedValue != next { tokens.wrappedValue = next }
    }

    /// One change of the text, from what was accepted: denied, it is put back where the user
    /// sees it; accepted, it goes to the host, converted to a token when the rule makes one.
    private func textChanged(from old: String, to new: String) {
        guard new != accepted else { return }
        guard ZTronSearchBehaviorRules.accepts(from: old, to: new, policy: options.textInputPolicy) else {
            accepted = old
            if isSearchable { barText = old } else { text.wrappedValue = old }
            return
        }
        accepted = new
        if let tokens, let converted = ZTronSearchBehaviorRules.converted(text: new, tokens: tokens.wrappedValue, rule: options.textToToken) {
            accepted = converted.text
            acceptedTokens = converted.tokens
            if isSearchable {
                barTokens = converted.tokens
                barText = converted.text
            }
            tokens.wrappedValue = converted.tokens
            text.wrappedValue = converted.text
        } else if isSearchable, text.wrappedValue != new {
            text.wrappedValue = new
        }
    }

    private func submitted() {
        if let tokens, let converted = ZTronSearchBehaviorRules.converted(text: text.wrappedValue, tokens: tokens.wrappedValue, rule: options.textToToken) {
            accepted = converted.text
            acceptedTokens = converted.tokens
            if isSearchable {
                barTokens = converted.tokens
                barText = converted.text
            }
            tokens.wrappedValue = converted.tokens
            text.wrappedValue = converted.text
            // The results are driven by the change of the bindings; a submit must search the
            // query as it now is.
            results.update(text: converted.text, tokens: converted.tokens)
        }
        if options.submitsSearch { results.submit() }
        options.onSubmit.forEach { $0() }
    }

    /// The delete key with no text before the caret: the last token goes, as on the field.
    private func backspace() -> Bool {
        guard let tokens,
              let next = ZTronSearchBehaviorRules.backspace(
                text: text.wrappedValue, tokens: tokens.wrappedValue, policy: options.tokenDeletion, veto: options.onTokenDelete
              )
        else { return false }
        tokens.wrappedValue = next
        return true
    }
}

/// Drives the suggestions and, under `.searchable`, presents them.
private struct ZTronBehaviorSuggestions<Schema: SearchSchema>: ViewModifier {
    let suggestions: ZTronSuggestionsModel<Schema>?
    let text: Binding<String>
    let presents: Bool

    func body(content: Content) -> some View {
        if let suggestions {
            content
                .modifier(ZTronBehaviorSuggestionList(suggestions: suggestions, presents: presents))
                .zTronSuggestions(suggestions, for: text)
        } else {
            content
        }
    }
}

private struct ZTronBehaviorSuggestionList<Schema: SearchSchema>: ViewModifier {
    @ObservedObject var suggestions: ZTronSuggestionsModel<Schema>
    let presents: Bool

    func body(content: Content) -> some View {
        if presents, #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) {
            content.searchSuggestions {
                ForEach(suggestions.suggestions) { suggestion in
                    Text(suggestion.text).searchCompletion(suggestion.text)
                }
            }
        } else {
            content
        }
    }
}

/// A token in the system search bar: its label, with its symbol when it has one.
private struct ZTronBehaviorTokenLabel<Schema: SearchSchema>: View {
    let token: ZTronSearchToken<Schema>

    var body: some View {
        if let systemImage = token.systemImage {
            Label(token.text, systemImage: systemImage)
        } else {
            Text(token.text)
        }
    }
}

private extension View {
    /// The delete key of a hardware keyboard, reported from iOS 17.
    @ViewBuilder
    func zTronBehaviorDeleteKey(_ action: @escaping () -> Bool) -> some View {
        if #available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *) {
            onKeyPress(.delete) { action() ? .handled : .ignored }
        } else {
            self
        }
    }
}
