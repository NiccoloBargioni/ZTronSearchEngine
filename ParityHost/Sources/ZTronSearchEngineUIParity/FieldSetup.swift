import Foundation

/// What a script asks both fields to be before its first step: the same state and the same
/// configuration, expressed once and applied to the UIKit reference and to the SwiftUI clone.
public struct FieldSetup: Codable, Hashable, Sendable {
    /// The placeholder. Both fields get the same string, so the comparison never depends on
    /// either side's localization of a default.
    public var prompt: String = "Search"
    public var text: String = ""
    public var tokens: [ParityTokenSpec] = []
    /// The Cancel button shows while editing: `UISearchBar` with the usual delegate code on the
    /// reference, `.searchCancelButton(.automatic)` on the clone. Off for every script but the
    /// cancel one, so that a difference in the button never hides a difference in the field.
    public var cancelButton = false
    /// Typed text that ends with this suffix becomes a token labelled with what precedes it
    /// (`replaceTextualPortion(of:with:at:)` on the reference, `.textToToken` on the clone).
    public var tokenSuffix: String?
    /// `allowsDeletingTokens` / `.tokenDeletion`.
    public var allowsDeletingTokens = true
    /// Labels of the tokens whose deletion the host vetoes: `.onTokenDelete` on the clone. UIKit
    /// has no per-token veto (section 12.3), so the reference turns `allowsDeletingTokens` off
    /// when every token of the setup is vetoed; a script vetoes all of its tokens or none.
    public var vetoedTokens: [String] = []

    public init(
        prompt: String = "Search", text: String = "", tokens: [ParityTokenSpec] = [], cancelButton: Bool = false,
        tokenSuffix: String? = nil, allowsDeletingTokens: Bool = true, vetoedTokens: [String] = []
    ) {
        self.prompt = prompt
        self.text = text
        self.tokens = tokens
        self.cancelButton = cancelButton
        self.tokenSuffix = tokenSuffix
        self.allowsDeletingTokens = allowsDeletingTokens
        self.vetoedTokens = vetoedTokens
    }

    /// What the reference's `allowsDeletingTokens` is set to: off when deletion is off, or when
    /// the host vetoes every token (UIKit's only way to say so).
    public var referenceAllowsDeletingTokens: Bool {
        guard allowsDeletingTokens else { return false }
        return tokens.isEmpty || !tokens.allSatisfy { vetoedTokens.contains($0.label) }
    }

    /// The label of the token `typed` turns into, if the rule applies.
    public func tokenLabel(for typed: String) -> String? {
        guard let tokenSuffix, typed.hasSuffix(tokenSuffix), typed.count > tokenSuffix.count else { return nil }
        return String(typed.dropLast(tokenSuffix.count))
    }
}
