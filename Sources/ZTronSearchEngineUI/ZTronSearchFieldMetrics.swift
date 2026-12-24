import SwiftUI

/// Insets, sizes and spacing of the search field: the single source the layout reads
/// (specification section 12.4).
///
/// The values are sampled from the UIKit reference by the parity host
/// (`ParityHost/Tools/sample.sh`), per iOS major version and per content size, not typed from
/// memory; `ZTronSearchFieldMetrics+Sampled.swift` is generated from those samples. Every
/// length is in points, measured from the field's own edges: "leading" and "top" are distances
/// from the field's leading and top edge, "trailing" from its trailing edge.
///
/// UIKit does not scale the field by one factor under Dynamic Type, so there is no base size
/// to multiply: each content size has its own set of metrics.
public struct ZTronSearchFieldMetrics: Sendable, Hashable {
    /// The scale of an SF Symbol, as UIKit picks it for the field's glyph and clear button.
    public enum SymbolScale: Sendable, Hashable {
        case small
        case medium
        case large

        var imageScale: Image.Scale {
            switch self {
            case .small: return .small
            case .medium: return .medium
            case .large: return .large
            }
        }
    }

    /// The content sizes of Dynamic Type, by the names SwiftUI gives them.
    public enum ContentSize: String, Sendable, Hashable, CaseIterable {
        case xSmall
        case small
        case medium
        case large
        case xLarge
        case xxLarge
        case xxxLarge
        case accessibility1
        case accessibility2
        case accessibility3
        case accessibility4
        case accessibility5

        public init(_ size: DynamicTypeSize) {
            switch size {
            case .xSmall: self = .xSmall
            case .small: self = .small
            case .medium: self = .medium
            case .large: self = .large
            case .xLarge: self = .xLarge
            case .xxLarge: self = .xxLarge
            case .xxxLarge: self = .xxxLarge
            case .accessibility1: self = .accessibility1
            case .accessibility2: self = .accessibility2
            case .accessibility3: self = .accessibility3
            case .accessibility4: self = .accessibility4
            case .accessibility5: self = .accessibility5
            @unknown default: self = .large
            }
        }

        /// The size's place among the twelve, from extra small (0) to AX5 (11): the number
        /// UIKit's font descriptors carry for it (`ZTronTextAdvance.bodyStyleLine`).
        var place: Int { Self.allCases.firstIndex(of: self) ?? 3 }
    }

    // MARK: The field

    /// Height of the field.
    public var fieldHeight: CGFloat
    public var cornerRadius: CGFloat

    // MARK: The search glyph

    /// The box of the search glyph: its leading and top edges, its width and height.
    public var glyphLeading: CGFloat
    public var glyphTop: CGFloat
    public var glyphWidth: CGFloat
    public var glyphHeight: CGFloat
    /// The glyph is drawn at the font's point size, at this scale.
    public var glyphScale: SymbolScale
    /// Whether the glyph stays while the field holds tokens or text. At the largest content
    /// sizes UIKit hides it and gives its room to the content.
    public var showsGlyphWithContent: Bool

    // MARK: Text

    /// Where the placeholder starts.
    public var textLeading: CGFloat
    /// Where tokens and text start.
    public var contentLeading: CGFloat
    /// Where the text area ends, without and with the clear button.
    public var textTrailing: CGFloat
    public var textTrailingWithClearButton: CGFloat
    /// The first baseline of the text.
    public var baseline: CGFloat
    /// Point size of the text and of the placeholder: the body style at this content size.
    public var fontSize: CGFloat

    // MARK: The clear button

    public var clearButtonWidth: CGFloat
    public var clearButtonHeight: CGFloat
    public var clearButtonTop: CGFloat
    public var clearButtonTrailing: CGFloat
    /// The clear symbol is drawn at the font's point size, at this scale.
    public var clearButtonScale: SymbolScale

    // MARK: Tokens

    public var tokenHeight: CGFloat
    public var tokenTop: CGFloat
    public var tokenCornerRadius: CGFloat
    /// Inset between a token's edge and its content, on each side.
    public var tokenHorizontalPadding: CGFloat
    /// Between a token's icon and its label.
    public var tokenIconSpacing: CGFloat
    /// Top of the label inside the token.
    public var tokenLabelTop: CGFloat
    /// Point size of a token's label.
    public var tokenFontSize: CGFloat
    /// Between two tokens.
    public var tokenSpacing: CGFloat
    /// From where the content starts to the first token.
    public var tokenLeadingInset: CGFloat
    /// From the last token to the text that follows it.
    public var tokenTextSpacing: CGFloat
    /// Widest a token gets before its label truncates with a tail ellipsis: this share of the
    /// text area's width, plus this many points.
    public var tokenWidthLimitShare: CGFloat
    public var tokenWidthLimitExtra: CGFloat
    /// While editing, content wider than the text area scrolls until its end, plus this much
    /// room for the caret, meets the end of the area: after a token, and after text. Sampled
    /// with one content, twelve tokens and then an "x": the room follows from the content's
    /// width (`ZTronRowWidth`), so from iOS 16 these stand only for a row that does not scroll
    /// to its end.
    public var caretRoomAfterToken: CGFloat
    public var caretRoomAfterText: CGFloat
    /// A token cut by the edge of the text area fades out over this length.
    public var overflowFadeLength: CGFloat

    // MARK: The Cancel button

    /// Between the field and the Cancel button.
    public var cancelButtonSpacing: CGFloat
    /// Top of the Cancel button, from the field's top; it can be negative.
    public var cancelButtonTop: CGFloat
    public var cancelButtonHeight: CGFloat
    /// Top and height of the label that holds the Cancel button's title, from the field's top.
    public var cancelTitleTop: CGFloat
    public var cancelTitleHeight: CGFloat
    /// Point size of the Cancel button's title. UIKit does not scale it with Dynamic Type.
    public var cancelFontSize: CGFloat

    // MARK: Animations

    /// Duration of the text-to-token insertion animation, in seconds; 0 when UIKit does not
    /// animate it.
    public var tokenInsertionDuration: Double
    /// Duration of the Cancel button's appearance and disappearance, in seconds.
    public var cancelAnimationDuration: Double

    // MARK: Design

    /// The weight of the field's text, placeholder and token fonts: the sampled one of the
    /// iOS major (regular before iOS 26, medium from it), or `.bold` under Bold Text
    /// (`legibilityWeight == .bold`), which UIKit applies to its text-style fonts and symbols.
    /// Bold Text has no variant in the samples, so the lengths are those of the sampled weight
    /// whatever the weight is (C1-s04-ui-07).
    public var fontWeight: Font.Weight = .regular
    /// The weight of the Cancel button's title: sampled as well, and regular on every sampled
    /// major so far; `.bold` under Bold Text.
    public var cancelFontWeight: Font.Weight = .regular
    /// What the field's background is made of on the iOS major.
    public var material: ZTronSearchFieldMaterial = .fill
    /// Whether the Cancel button is a symbol (from iOS 26: an xmark in a glass circle, which
    /// UIKit names "Close") rather than a title.
    public var cancelIsSymbol = false
    /// The edge of the text area the tokens and text stand against under a right-to-left
    /// interface: the right one (leading) before iOS 26, the left one from it.
    public var rightToLeftContentAlignment: ZTronSearchFieldEdge = .right
    /// Whether text the user types into an empty field (no tokens, no text) starts a paragraph
    /// in the keyboard's direction, aligned to its natural edge: Latin typed under a
    /// right-to-left interface then stands against the left edge. iOS 18 does (the 18.6
    /// `submit` cells); iOS 17 keeps the interface's direction.
    public var typedParagraphFollowsKeyboard = false
    /// Whether a touch anywhere in a token's slot (the token plus its insets) selects it. From
    /// iOS 26 it does; before, only a touch on the token's leading half does, and one on its
    /// trailing half does nothing.
    public var tokenTouchSelectsAnywhere = false
    /// Whether the caret after typed text that runs against the row's direction (Latin typed
    /// behind tokens under a right-to-left interface) stands at the row's start, next to the
    /// first token, so that an overflowing row shows its start while editing. iOS 17 and 18
    /// do (the caret at x 344.67 after an x in the 17.5 and 18.6 `token-overflow` cells);
    /// from iOS 26 the caret stays after the text.
    public var caretAfterOppositeRunAtRowStart = false
    /// Whether an overflowing row of a field that is not editing shows its paragraph's start.
    /// From iOS 26 it does (27.0 under right to left: the first token at x 245.18); iOS 17
    /// and 18 show the row's left end, its end under right to left.
    public var idleRowShowsStart = false
    /// Whether the strip at the field's right end that belongs to the clear button
    /// (`ZTronSearchField.clearTouchRegion`) is the same under a right-to-left interface as
    /// under a left-to-right one. From iOS 26 it is (27.0 at L, a field that ends at 385 pt:
    /// from 337.00 pt, 48 pt, where the text rectangle ends at 345.33). On iOS 17 and 18 the
    /// strip of a right-to-left interface starts at the text rectangle's right edge (17.5:
    /// from 353.67 pt at L and from 374.00 pt at AX5).
    public var clearStripSameInBothDirections = false
    /// Whether, under a right-to-left interface, a row with tokens stands on the device pixel at
    /// or left of its laid-out place, as UIKit's line origin does, rather than on the nearest
    /// one, where SwiftUI rounds it. iOS 17 and 18 do (the iPad (10th generation) at 2x: the
    /// first token at x 699.75, its laid-out 700.33 floored less the text's sub-pixel shift);
    /// at 3x the row lies on the grid and nothing moves. Not on 27, whose row already stands
    /// up to a pixel left on the iPad; 26 is not measured.
    public var rightToLeftRowFloorsToPixels = false
    /// Whether the text's baseline is UIKit's line-origin rule at the running scale rather than
    /// the sampled (3x) baseline: the line's origin at 2 + (`fieldHeight` − 4 − line) / 2 rounded
    /// to a device pixel, the baseline at that plus the ascender, rounded again. With the system
    /// font's line it reproduces every sampled baseline of iOS 17 and 18 at 3x, and gives the 2x
    /// one (24.0 pt at the large size, where the sampled 24.33 falls at 24.5). It fits 1 of 12
    /// sampled baselines on 26 and on 27, which keep the sampled one.
    public var textBaselineFromFontLine = false
    /// Whether a token that stands off the pixel grid has its icon resampled there with its
    /// label, rather than kept on the nearest pixel. UIKit puts a token's view at a place that
    /// is not always on the grid (after typed text under right to left; at some content sizes
    /// and scales by its line, `ZTronSearchField.tokenLabelTop`): iOS 17 draws the icon on its
    /// pixel all the same, iOS 18 resamples it like the label. 26 and 27 are not measured and
    /// keep the icon on its pixel.
    public var tokenIconResampledWithLabel = false
    /// Whether the placeholder, the tokens' fills and the Cancel xmark were fitted over light
    /// Liquid Glass for this major (`ZTronGlassVibrancy`). The reference draws them through the
    /// glass's vibrancy (a `vibrantColorMatrix` filter that computes each pixel from the glass
    /// beneath it), which the sampler's white-and-black solve does not capture. Fitted on 27.0
    /// only (iPhone 15, light, L, left to right); 26 keeps the sampled colors until it is measured.
    /// Drawn only in light, standard contrast, with transparency on, at every content size,
    /// direction, scale and weight (`ZTronSearchField.drawsLightGlassVibrancy`).
    public var lightGlassVibrancy = false
    /// How far the Cancel xmark stands from its circle's middle, in points, toward the right,
    /// where the Cancel button is a symbol (`cancelIsSymbol`). On 27.0 the reference's image view
    /// stands 1/3 pt left of it (x 10.33 in the 44 pt circle, where centering the 22.67 pt image
    /// gives 10.67; light and dark alike). Applied only where it was measured
    /// (`ZTronSearchField.cancelSymbolOffset`); 0 where it was not.
    public var cancelSymbolOffset: CGFloat = 0

    public init(
        fieldHeight: CGFloat, cornerRadius: CGFloat,
        glyphLeading: CGFloat, glyphTop: CGFloat, glyphWidth: CGFloat, glyphHeight: CGFloat,
        glyphScale: SymbolScale, showsGlyphWithContent: Bool,
        textLeading: CGFloat, contentLeading: CGFloat, textTrailing: CGFloat, textTrailingWithClearButton: CGFloat,
        baseline: CGFloat, fontSize: CGFloat,
        clearButtonWidth: CGFloat, clearButtonHeight: CGFloat, clearButtonTop: CGFloat, clearButtonTrailing: CGFloat,
        clearButtonScale: SymbolScale,
        tokenHeight: CGFloat, tokenTop: CGFloat, tokenCornerRadius: CGFloat, tokenHorizontalPadding: CGFloat,
        tokenIconSpacing: CGFloat, tokenLabelTop: CGFloat, tokenFontSize: CGFloat, tokenSpacing: CGFloat,
        tokenLeadingInset: CGFloat, tokenTextSpacing: CGFloat, tokenWidthLimitShare: CGFloat, tokenWidthLimitExtra: CGFloat,
        caretRoomAfterToken: CGFloat, caretRoomAfterText: CGFloat, overflowFadeLength: CGFloat,
        cancelButtonSpacing: CGFloat, cancelButtonTop: CGFloat, cancelButtonHeight: CGFloat,
        cancelTitleTop: CGFloat, cancelTitleHeight: CGFloat, cancelFontSize: CGFloat,
        tokenInsertionDuration: Double, cancelAnimationDuration: Double
    ) {
        self.fieldHeight = fieldHeight
        self.cornerRadius = cornerRadius
        self.glyphLeading = glyphLeading
        self.glyphTop = glyphTop
        self.glyphWidth = glyphWidth
        self.glyphHeight = glyphHeight
        self.glyphScale = glyphScale
        self.showsGlyphWithContent = showsGlyphWithContent
        self.textLeading = textLeading
        self.contentLeading = contentLeading
        self.textTrailing = textTrailing
        self.textTrailingWithClearButton = textTrailingWithClearButton
        self.baseline = baseline
        self.fontSize = fontSize
        self.clearButtonWidth = clearButtonWidth
        self.clearButtonHeight = clearButtonHeight
        self.clearButtonTop = clearButtonTop
        self.clearButtonTrailing = clearButtonTrailing
        self.clearButtonScale = clearButtonScale
        self.tokenHeight = tokenHeight
        self.tokenTop = tokenTop
        self.tokenCornerRadius = tokenCornerRadius
        self.tokenHorizontalPadding = tokenHorizontalPadding
        self.tokenIconSpacing = tokenIconSpacing
        self.tokenLabelTop = tokenLabelTop
        self.tokenFontSize = tokenFontSize
        self.tokenSpacing = tokenSpacing
        self.tokenLeadingInset = tokenLeadingInset
        self.tokenTextSpacing = tokenTextSpacing
        self.tokenWidthLimitShare = tokenWidthLimitShare
        self.tokenWidthLimitExtra = tokenWidthLimitExtra
        self.caretRoomAfterToken = caretRoomAfterToken
        self.caretRoomAfterText = caretRoomAfterText
        self.overflowFadeLength = overflowFadeLength
        self.cancelButtonSpacing = cancelButtonSpacing
        self.cancelButtonTop = cancelButtonTop
        self.cancelButtonHeight = cancelButtonHeight
        self.cancelTitleTop = cancelTitleTop
        self.cancelTitleHeight = cancelTitleHeight
        self.cancelFontSize = cancelFontSize
        self.tokenInsertionDuration = tokenInsertionDuration
        self.cancelAnimationDuration = cancelAnimationDuration
    }

    /// The major version of the OS the process runs on.
    static var runningMajorVersion: Int {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    }

    /// The sampled version nearest to an OS major version; the newer one on a tie. The version
    /// is held to a range no OS has left, so that the distance cannot overflow (D209).
    static func nearestSampledVersion(to version: Int) -> Int? {
        let version = min(max(version, 0), 10_000)
        return sampledVersions.min { first, second in
            let a = abs(first - version), b = abs(second - version)
            return a == b ? first > second : a < b
        }
    }

    /// The iOS major versions the UIKit reference was sampled on, ascending.
    public static var sampledMajorVersions: [Int] { sampledVersions }

    /// The sampled version whose record stands in for `version`, and whether that is `version`
    /// itself. A field on a version that was never sampled follows the nearest sampled one
    /// (the newer on a tie) for its metrics, its colors and its behavior record, without a
    /// word: this is where a host or a test can see the stand-in. Section 12.4 wants every
    /// matrix version sampled; the parity host's `Tools/sample.sh` records a new one (D36).
    public static func sampledVersion(standingInFor version: Int) -> (version: Int, isSampled: Bool)? {
        guard let nearest = nearestSampledVersion(to: version) else { return nil }
        return (nearest, nearest == version)
    }

    /// The metrics for the OS the process runs on, at the default content size.
    public static var current: ZTronSearchFieldMetrics {
        metrics(forMajorVersion: runningMajorVersion, contentSize: .large)
    }

    /// The metrics sampled for an iOS major version and a content size; those of the nearest
    /// sampled version when that one was never sampled.
    public static func metrics(forMajorVersion version: Int, contentSize: ContentSize) -> ZTronSearchFieldMetrics {
        metrics(forMajorVersion: version, contentSize: contentSize, displayScale: nil)
    }

    /// Whether a major's lengths were sampled on a screen of `displayScale` pixels per point:
    /// the scale of its full sample, or one it has a second table for. What is fitted to the
    /// sampled lengths to the pixel (the glyph's mask) holds only there.
    static func isSampled(forMajorVersion version: Int, displayScale: CGFloat) -> Bool {
        guard let nearest = nearestSampledVersion(to: version), displayScale > 0, displayScale < 100 else { return false }
        let scale = Int(displayScale.rounded())
        return sampledScales[nearest] == scale || sampled(forMajorVersion: nearest, scale: scale) != nil
    }

    /// The same, on a screen of `displayScale` pixels per point. UIKit lays the field out on
    /// the screen's pixels, so some lengths differ between screens by a fraction of a point
    /// (the extra-small clear button is 16.67 pt wide at 3x and 16.0 at 2x): where the major
    /// was also sampled on a screen of that scale, those are the lengths; elsewhere, and
    /// without a scale, the ones of the major's full sample (3x on every major so far).
    public static func metrics(forMajorVersion version: Int, contentSize: ContentSize, displayScale: CGFloat?) -> ZTronSearchFieldMetrics {
        guard let nearest = nearestSampledVersion(to: version), let full = sampled(forMajorVersion: nearest) else { return fallback }
        let table = displayScale.flatMap { scale in
            scale > 0 && scale < 100 ? sampled(forMajorVersion: nearest, scale: Int(scale.rounded())) : nil
        } ?? full
        var metrics = table[contentSize] ?? full[contentSize] ?? full[.large] ?? fallback
        if let design = ZTronSearchFieldDesign.sampled[nearest] {
            metrics.fontWeight = design.fontWeight
            metrics.cancelFontWeight = design.cancelFontWeight
            metrics.material = design.material
            metrics.cancelIsSymbol = design.cancelIsSymbol
            metrics.rightToLeftContentAlignment = design.rightToLeftContentAlignment
            metrics.typedParagraphFollowsKeyboard = design.typedParagraphFollowsKeyboard
            metrics.tokenTouchSelectsAnywhere = design.tokenTouchSelectsAnywhere
            metrics.caretAfterOppositeRunAtRowStart = design.caretAfterOppositeRunAtRowStart
            metrics.idleRowShowsStart = design.idleRowShowsStart
            metrics.clearStripSameInBothDirections = design.clearStripSameInBothDirections
            metrics.lightGlassVibrancy = design.lightGlassVibrancy
            metrics.cancelSymbolOffset = design.cancelSymbolOffset
            metrics.rightToLeftRowFloorsToPixels = design.rightToLeftRowFloorsToPixels
            metrics.textBaselineFromFontLine = design.textBaselineFromFontLine
            metrics.tokenIconResampledWithLabel = design.tokenIconResampledWithLabel
        }
        return metrics
    }

    /// The same, with the weight Bold Text asks for. The lengths are the sampled ones at every
    /// content size: there is no Bold Text sample to take them from yet.
    public static func metrics(
        forMajorVersion version: Int, contentSize: ContentSize, legibilityWeight: LegibilityWeight?, displayScale: CGFloat? = nil
    ) -> ZTronSearchFieldMetrics {
        var metrics = metrics(forMajorVersion: version, contentSize: contentSize, displayScale: displayScale)
        if legibilityWeight == .bold {
            metrics.fontWeight = .bold
            metrics.cancelFontWeight = .bold
        }
        return metrics
    }

    // MARK: Tokens that follow their label

    /// The height of a token whose label's line is `labelHeight` tall: the sampled height, grown
    /// by what the label is taller than the sampled label (the sampled height less the label's
    /// top inset on both sides). Sampled under English, where the system font's line is the
    /// sampled label; under an Arabic interface the system font is SF Arabic, whose line is
    /// 2 pt taller at the default size, and the reference's token grows with it (26.33 pt
    /// against 24.33: C1-s04-ui-09). A label within half a point of the sample is the sample,
    /// measured, and a shorter one never shrinks the token.
    public func tokenHeight(forLabelHeight labelHeight: CGFloat?) -> CGFloat {
        tokenHeight + tokenGrowth(forLabelHeight: labelHeight)
    }

    /// The top of a token that grew: it stays centered where the sampled token is.
    public func tokenTop(forLabelHeight labelHeight: CGFloat?) -> CGFloat {
        tokenTop - tokenGrowth(forLabelHeight: labelHeight) / 2
    }

    private func tokenGrowth(forLabelHeight labelHeight: CGFloat?) -> CGFloat {
        let sampledLabel = tokenHeight - 2 * tokenLabelTop
        guard let labelHeight, labelHeight > sampledLabel + 0.5 else { return 0 }
        return labelHeight - sampledLabel
    }
}

/// What the UIKit reference does where the specification says "recorded, never assumed"
/// (section 12.2, rule 5). The parity host records it per iOS major version; the field follows
/// the record of the version it runs on.
public struct ZTronSearchFieldBehavior: Sendable, Hashable {
    /// The clear button removes the tokens along with the text.
    public var clearRemovesTokens: Bool
    /// The clear button, tapped while the field is not editing, gives it focus.
    public var clearBeginsEditing: Bool
    /// Typing while a token is selected replaces the token.
    public var typingReplacesSelectedTokens: Bool
    /// The search key leaves the field editing.
    public var submitKeepsEditing: Bool
    /// A token made from the typed text comes out selected.
    public var conversionSelectsToken: Bool

    public init(
        clearRemovesTokens: Bool, clearBeginsEditing: Bool, typingReplacesSelectedTokens: Bool, submitKeepsEditing: Bool,
        conversionSelectsToken: Bool
    ) {
        self.clearRemovesTokens = clearRemovesTokens
        self.clearBeginsEditing = clearBeginsEditing
        self.typingReplacesSelectedTokens = typingReplacesSelectedTokens
        self.submitKeepsEditing = submitKeepsEditing
        self.conversionSelectsToken = conversionSelectsToken
    }

    /// The behavior recorded for an iOS major version; that of the nearest sampled version when
    /// that one was never sampled.
    public static func behavior(forMajorVersion version: Int) -> ZTronSearchFieldBehavior? {
        ZTronSearchFieldMetrics.nearestSampledVersion(to: version).flatMap { sampled[$0] }
    }
}

/// The named colors of the asset catalog (specification section 12.4).
///
/// SwiftUI has no semantic fill colors on iOS 15, so the package ships an asset catalog whose
/// colors carry light, dark and increased-contrast variants copied from the UIKit values.
public enum ZTronSearchColor: String, CaseIterable, Sendable {
    /// UIKit's tertiary system fill: the field's background.
    case searchFieldFill
    case tokenFill
    /// The label and icon of a token that is not selected.
    case tokenText
    case tokenSelectedFill
    case tokenSelectedText
    case placeholderText
    case clearGlyph
    /// The search glyph: secondary label before iOS 26, label from it.
    case glyph

    /// The colorset of this color for an iOS major version: `<name>-<major>`, where the major
    /// is the nearest sampled one, the rule the metrics and behavior follow. The generator
    /// writes one colorset per color and sampled major, so every name this returns exists.
    public func assetName(forMajorVersion version: Int) -> String {
        let sampled = ZTronSearchFieldMetrics.nearestSampledVersion(to: version) ?? ZTronSearchFieldMetrics.sampledColorVersions.last ?? version
        return "\(rawValue)-\(sampled)"
    }

    /// The color sampled for the OS the process runs on.
    public var color: Color {
        Color(assetName(forMajorVersion: ZTronSearchFieldMetrics.runningMajorVersion), bundle: .module)
    }
}

/// What the search field's background is made of, as sampled from the UIKit reference.
public enum ZTronSearchFieldMaterial: String, Sendable {
    /// A plain fill (`ZTronSearchColor.searchFieldFill`): iOS 15 to 18.
    case fill
    /// Liquid Glass: from iOS 26, drawn with the system's glass effect where SwiftUI has it.
    case glass
}

/// The parts of the field's design that change with the iOS major as a whole rather than with
/// the content size: the font weights and the background's material. Sampled from UIKit by the
/// parity host and written by the generator (`ZTronSearchFieldMetrics+Sampled.swift`).
struct ZTronSearchFieldDesign: Sendable {
    var fontWeight: Font.Weight
    var cancelFontWeight: Font.Weight
    var material: ZTronSearchFieldMaterial
    var cancelIsSymbol: Bool
    var rightToLeftContentAlignment: ZTronSearchFieldEdge
    var typedParagraphFollowsKeyboard: Bool
    var tokenTouchSelectsAnywhere: Bool
    var caretAfterOppositeRunAtRowStart: Bool
    var idleRowShowsStart: Bool
    var clearStripSameInBothDirections: Bool
    var lightGlassVibrancy: Bool
    var cancelSymbolOffset: CGFloat
    var rightToLeftRowFloorsToPixels: Bool
    var textBaselineFromFontLine: Bool
    var tokenIconResampledWithLabel: Bool
}

/// An edge of the field, whatever the layout direction.
public enum ZTronSearchFieldEdge: String, Sendable {
    case left
    case right
}
