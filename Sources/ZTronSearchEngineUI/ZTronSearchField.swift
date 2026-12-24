import SwiftUI
import ZTronSearchEngine

/// A pure SwiftUI search field with native search tokens (specification section 12).
///
/// It is built from `TextField`, `FocusState` and an asset catalog, all available on iOS 15,
/// and never from a platform view. Layout is search glyph, tokens, text input, clear button, in
/// that order: tokens always precede text, so the textual range is the trailing input and the
/// `text` binding never contains a token.
///
/// Every length the layout uses comes from ``ZTronSearchFieldMetrics``, sampled from the UIKit
/// field per iOS version and per content size; nothing here is a constant of its own.
///
/// Focus, submit and keyboard use SwiftUI's own modifiers: `.focused($isFocused)` on the field
/// reaches its inner input, `.onSubmit` fires on the search key, and `.submitLabel(.search)` is
/// applied by default. On iPadOS 17 SwiftUI can drop that focus state while the field goes on
/// editing (a hardware keyboard that goes away mid-edit): the binding then reads false, setting it
/// false ends nothing, and `onEditingChanged` is what follows editing. The field never debounces
/// and never talks to a results model.
public struct ZTronSearchField<Schema: SearchSchema>: View {
    @Binding private var text: String
    @Binding private var tokens: [ZTronSearchToken<Schema>]
    private let prompt: Text?
    /// The prompt as the inner input carries it on iOS 17, whose editing-reporting initializer
    /// takes a title, not a `Text` (see `editingReportingInput`); empty for a `Text` prompt.
    private let promptTitle: ZTronPromptTitle
    private let externalSelection: Binding<Set<UUID>>?

    @State private var core = ZTronSearchFieldCore<Schema>()
    /// What the inner input holds: the text behind a sentinel, or behind two (see `setBuffer`).
    @State private var buffer = ZTronSearchFieldCore<Schema>.sentinel
    /// The text the inner input was last given.
    @State private var inputRecord = ZTronSearchInputRecord()
    @State private var ownSelection: Set<UUID> = []
    /// The begin-editing request was already put to the policy and logged, by a tap.
    @State private var beginRequested = false
    /// The search key was pressed and focus is to stay, where the reference keeps it.
    @State private var restoresFocus = false
    /// A token was tapped while the field was not editing: it is selected once editing began.
    @State private var tappedWhileIdle: UUID?
    /// Width of the Cancel button's title, as laid out.
    @State private var cancelTitleWidth: CGFloat = 0
    /// The selection of the inner input, where the system reports it (iOS 18 and later).
    @State private var inputSelection: Any?
    /// Counts the times the inner input reported its selection.
    @State private var inputSelectionReports = 0
    /// The height of a token label's line in the field's own environment (font, locale), as
    /// laid out; the sampled one until measured.
    @State private var tokenLabelHeight: CGFloat?
    /// How far the text's baseline sits below the sampled one because the line of the
    /// interface language is not the sampled, English line (see `lineProbes`).
    @State private var textBaselineShift: CGFloat = 0
    /// How much taller the line of the interface language is than the sampled, English line,
    /// above its baseline and in all, as laid out (see `lineProbes`): zero under English.
    @State private var textLineGrowth = ZTronLineProbe()
    /// How much higher above its baseline a token label's line reaches than the sampled line
    /// (see `lineProbes`): 0.66 pt under Arabic at the default size, 0 under English.
    @State private var tokenLabelRise: CGFloat = 0
    /// A touch on the empty part of a row laid out against the interface's direction asked
    /// for the caret at the start of the text, once the input has focus (see `rowDirection`).
    @State private var caretToTextStart = false
    /// The direction of the paragraph of text the host set, by its first strong character;
    /// `nil` for text the user typed (or none), which runs in the interface's direction.
    @State private var hostTextDirection: LayoutDirection?
    /// The user deleted a token with the delete key under a right-to-left interface: the
    /// reference's content then stands against the left edge (see `contentEdge`).
    @State private var deletionMovedContentLeft = false
    /// The direction of a paragraph the user began by typing into an empty field (no tokens,
    /// no text), by its first strong character, on a major where such a paragraph follows the
    /// keyboard (`typedParagraphFollowsKeyboard`, iOS 18); `nil` otherwise.
    @State private var typedParagraphDirection: LayoutDirection?
    /// Where the text area and the row of tokens and text are, in global coordinates: what a
    /// touch on the field is checked against to tell the empty part of the area.
    @State private var rowGeometry: ZTronRowGeometry?
    /// Where each token's slot is, in the field's coordinates (see `touched`).
    @State private var tokenSlots = ZTronTokenSlots()
    /// Where the row's first token is laid out, its left edge in global coordinates, before
    /// any shift is drawn (see `rowPixelOffset`).
    @State private var firstTokenX: CGFloat?
    /// The text the input's hidden copy last laid out, and how wide it made it (see
    /// `tokenSubpixelShift`).
    @State private var placedText: ZTronPlacedText?
    /// UIKit's editing as the inner input reports it, which the focus state is checked against
    /// where the two can disagree (iOS 17: `takesEditingFromInput`).
    @State private var inputFocus = ZTronInputFocus()
    /// The input is disabled for a moment to make UIKit end editing, where its focus state was
    /// already lost (iOS 17: `ZTronInputFocus.Step.disableInput`).
    @State private var inputResigning = false
    /// Counts the disables, so that a disable's time limit ends only that disable.
    @State private var inputResignings = 0
    @FocusState private var isFocused: Bool

    @Environment(\.zTronSearchField) private var configuration
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// The coordinate space of the text area: where a token is, relative to the edges that cut it.
    private let textArea = "ztron.search.textArea"
    /// The coordinate space of the field: where a touch landed, and where the tokens' slots are.
    private let fieldSpace = "ztron.search.field"

    /// - Parameters:
    ///   - text: the textual portion only, never a token.
    ///   - tokens: the tokens, in order.
    ///   - prompt: localized by the host; `nil` = "Search". On iOS 17 the inner input cannot
    ///     carry a `Text` as the placeholder assistive technologies and XCUITest read (its label
    ///     is still the prompt); a prompt given as a key or a string can (the other
    ///     initializers). On iOS 17 the default "Search" is that placeholder in the app's
    ///     language and the label in the environment's locale; elsewhere both follow the
    ///     environment's locale.
    ///   - tokenSelection: `nil` = the field owns selection.
    public init(
        text: Binding<String>,
        tokens: Binding<[ZTronSearchToken<Schema>]>,
        prompt: Text? = nil,
        tokenSelection: Binding<Set<UUID>>? = nil
    ) {
        _text = text
        _tokens = tokens
        self.prompt = prompt
        promptTitle = .verbatim(prompt == nil ? ZTronSearchStrings.search : "")
        externalSelection = tokenSelection
    }

    /// A prompt localized as `Text(_:)` localizes a key: in the main bundle.
    public init(
        text: Binding<String>,
        tokens: Binding<[ZTronSearchToken<Schema>]>,
        prompt: LocalizedStringKey,
        tokenSelection: Binding<Set<UUID>>? = nil
    ) {
        _text = text
        _tokens = tokens
        self.prompt = Text(prompt)
        promptTitle = .key(prompt)
        externalSelection = tokenSelection
    }

    /// A prompt the host has localized, shown as it is.
    @_disfavoredOverload
    public init<S: StringProtocol>(
        text: Binding<String>,
        tokens: Binding<[ZTronSearchToken<Schema>]>,
        prompt: S,
        tokenSelection: Binding<Set<UUID>>? = nil
    ) {
        _text = text
        _tokens = tokens
        self.prompt = Text(verbatim: String(prompt))
        promptTitle = .verbatim(String(prompt))
        externalSelection = tokenSelection
    }

    private var metrics: ZTronSearchFieldMetrics {
        .metrics(
            forMajorVersion: ZTronSearchFieldMetrics.runningMajorVersion, contentSize: .init(dynamicTypeSize), legibilityWeight: legibilityWeight,
            displayScale: displayScale
        )
    }

    /// The font of the text, the placeholder and both symbols: the sampled point size of the
    /// content size, at the weight Bold Text asks for (12.2 rule 9: the text follows `.body`).
    private func textFont(_ metrics: ZTronSearchFieldMetrics) -> Font {
        .system(size: metrics.fontSize, weight: metrics.fontWeight)
    }

    private func tokenFont(_ metrics: ZTronSearchFieldMetrics) -> Font {
        .system(size: metrics.tokenFontSize, weight: metrics.fontWeight)
    }

    public var body: some View {
        let metrics = metrics
        let conversionAnimation = hostConversionAnimation(metrics)
        HStack(alignment: .top, spacing: 0) {
            field(metrics)
                .transaction { transaction in
                    if case .some(let animation) = conversionAnimation { transaction.animation = animation }
                }
            if showsCancelButton {
                cancelButton(metrics)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .frame(height: metrics.fieldHeight)
        .animation(.easeInOut(duration: metrics.cancelAnimationDuration), value: showsCancelButton)
        .onAppear(perform: synchronize)
        .onChange(of: text) { _ in synchronize() }
        .onChange(of: tokens) { _ in synchronize() }
        .onChange(of: externalSelection?.wrappedValue) { _ in synchronize() }
        // What the inner input holds is passed up as a preference, and a change the user made
        // to it is acted on from there: SwiftUI applies what a preference's action changes in
        // the frame it is in, where it applies what an `onChange` action changes a frame later.
        .preference(key: ZTronSearchInputKey.self, value: buffer)
        .onPreferenceChange(ZTronSearchInputKey.self) { raw in
            guard let held = inputRecord.held else { return }
            inputRecord.held = nil
            inputChanged(from: held, to: raw)
        }
        .onChange(of: inputSelectionReports) { _ in inputSelectionMoved() }
        .onChange(of: isFocused) { focusStateChanged(to: $0) }
        .background(lineProbes(metrics))
        .onPreferenceChange(ZTronLineProbesKey.self) { lines in
            tokenLabelHeight = lines[.tokenLabel].map(\.height)
            if let label = lines[.tokenLabel], let sampled = lines[.sampledText] {
                tokenLabelRise = label.baseline - sampled.baseline
            }
            textBaselineShift = Self.baselineShift(of: lines[.text], from: lines[.sampledText])
            textLineGrowth = Self.lineGrowth(of: lines[.text], from: lines[.sampledText])
        }
        .onPreferenceChange(ZTronPlacedTextKey.self) { placedText = $0 }
    }

    /// The animation of a conversion the host made through the bindings (section 12.2 rule 4:
    /// a token appended and the text cleared, inside `withAnimation`), in the update that
    /// shows it: the field's own, the one `textToToken` gets, in place of the host's. The
    /// reference's `replaceTextualPortion` inserts the token with UIKit's animation whatever
    /// the host wraps it in; SwiftUI's default animation would take some 350 ms. `nil` in
    /// any other update; `.none` inside it where the reference animates nothing.
    private func hostConversionAnimation(_ metrics: ZTronSearchFieldMetrics) -> Animation?? {
        guard core.isEditing, !core.text.isEmpty, text.isEmpty, tokens.count == core.tokens.count + 1,
              Array(tokens.dropLast()) == core.tokens else { return nil }
        let duration = metrics.tokenInsertionDuration
        return .some(duration >= Self.shortestAnimation ? .easeOut(duration: duration) : nil)
    }

    /// How far a line laid out in the field's language puts its baseline below where the
    /// sampled line puts it, when both are centred in the same height: half of what the one
    /// grew above its baseline less what it grew below. Zero until both are measured, and
    /// within a pixel of zero under English.
    static func baselineShift(of line: ZTronLineProbe?, from sampled: ZTronLineProbe?) -> CGFloat {
        guard let line, let sampled else { return 0 }
        let ascent = line.baseline - sampled.baseline
        let descent = (line.height - line.baseline) - (sampled.height - sampled.baseline)
        return (ascent - descent) / 2
    }

    /// How much taller `line` is than `sampled`, above its baseline (`baseline`) and in all
    /// (`height`); zero until both are measured.
    static func lineGrowth(of line: ZTronLineProbe?, from sampled: ZTronLineProbe?) -> ZTronLineProbe {
        guard let line, let sampled else { return ZTronLineProbe() }
        return ZTronLineProbe(height: line.height - sampled.height, baseline: line.baseline - sampled.baseline)
    }

    /// Where the text's baseline stands, from the field's top. On a major that follows UIKit's
    /// line-origin rule (`textBaselineFromFontLine`, iOS 17 and 18) it is that rule at the
    /// running scale, on the line of the interface language (`languageLine`); elsewhere the
    /// sampled baseline moved by the language's line (`textBaselineShift`). At 3x the two
    /// agree; at 2x the sampled 24.33 pt would fall at 24.5 where UIKit draws at 24.0 (the
    /// iPad (10th generation), section 13.2 of the parity host's MEASUREMENTS.md, X1).
    private func textBaseline(_ metrics: ZTronSearchFieldMetrics) -> CGFloat {
        guard metrics.textBaselineFromFontLine, displayScale > 0,
              let system = ZTronTextAdvance.line(size: metrics.fontSize) else { return metrics.baseline + textBaselineShift }
        let line = Self.languageLine(style: bodyStyleLine(metrics), system: system, growth: textLineGrowth, scale: displayScale)
        return Self.fontLineBaseline(fieldHeight: metrics.fieldHeight, ascender: line.ascender, lineHeight: line.height, scale: displayScale)
    }

    /// Where the placeholder's baseline stands, from the field's top: UIKit's label rule
    /// (`placeholderLabelBaseline`) on the line of the interface language where the major
    /// follows the font's line, the text's baseline elsewhere. The two rules give one baseline
    /// on the system font's line at every content size at 2x and 3x; on the taller Arabic line
    /// at 3x they are a pixel apart at the extra-small, XXL and AX5 sizes, where UIKit's
    /// placeholder stands a pixel above the text that replaces it (section 14.6 of the parity
    /// host's MEASUREMENTS.md, cause 8).
    private func placeholderBaseline(_ metrics: ZTronSearchFieldMetrics) -> CGFloat {
        guard metrics.textBaselineFromFontLine, displayScale > 0,
              let system = ZTronTextAdvance.line(size: metrics.fontSize) else { return textBaseline(metrics) }
        let line = Self.languageLine(style: bodyStyleLine(metrics), system: system, growth: textLineGrowth, scale: displayScale)
        return Self.placeholderLabelBaseline(
            fieldHeight: metrics.fieldHeight, ascender: line.ascender, lineHeight: line.height, scale: displayScale
        )
    }

    /// The body text style's line at the field's content size, from CoreText; `nil` where the
    /// probes read no taller line than the system font's, which is where nothing asks for it.
    private func bodyStyleLine(_ metrics: ZTronSearchFieldMetrics) -> (ascender: CGFloat, height: CGFloat)? {
        guard Self.isGrown(textLineGrowth) else { return nil }
        return ZTronTextAdvance.bodyStyleLine(
            size: metrics.fontSize, contentSizePlace: ZTronSearchFieldMetrics.ContentSize(dynamicTypeSize).place
        )
    }

    /// Whether the probes read a line of the interface language that is not the system font's.
    static func isGrown(_ growth: ZTronLineProbe) -> Bool {
        abs(growth.height) > 0.01 || abs(growth.baseline) > 0.01
    }

    /// The line the text stands on under the interface language: the system font's own
    /// (`system`) where the field's probes read no taller line (`growth`), which is every
    /// English field; where they do, the body text style's line as CoreText gives it (`style`,
    /// `ZTronTextAdvance.bodyStyleLine`), which is UIKit's to the fourth decimal.
    ///
    /// The probes know the taller line only to a pixel, and the rule rounds twice: on the
    /// 17.5 iPad at 2x under Arabic they read the baseline 1.0 pt below the English one where
    /// UIKit's ascender is 0.71 pt longer, which put the text a pixel high at the extra-small
    /// size and at AX5 (section 14.6 of the parity host's MEASUREMENTS.md). They still say
    /// whether the style's line is the one laid out: a style line more than a pixel taller or
    /// shorter than the probes' (two pixels for the ascender, the difference of two rounded
    /// baselines) is another line, of a system that does not read the descriptor as 17.5
    /// does, and the probes' is used.
    static func languageLine(
        style: (ascender: CGFloat, height: CGFloat)?, system: (ascender: CGFloat, height: CGFloat), growth: ZTronLineProbe,
        scale: CGFloat
    ) -> (ascender: CGFloat, height: CGFloat) {
        laidOutStyleLine(style: style, system: system, growth: growth, scale: scale)
            ?? (ascender: system.ascender + growth.baseline, height: system.height + growth.height)
    }

    /// The body style's line (`style`) where it is the taller line the probes read; `nil`
    /// where they read none, or another (see `languageLine`).
    static func laidOutStyleLine(
        style: (ascender: CGFloat, height: CGFloat)?, system: (ascender: CGFloat, height: CGFloat), growth: ZTronLineProbe,
        scale: CGFloat
    ) -> (ascender: CGFloat, height: CGFloat)? {
        guard isGrown(growth), let style, scale > 0 else { return nil }
        let pixel = 1 / scale
        guard abs(style.height - (system.height + growth.height)) <= pixel + 0.01,
              abs(style.ascender - (system.ascender + growth.baseline)) <= 2 * pixel + 0.01 else { return nil }
        return style
    }

    /// UIKit's baseline for a line of `lineHeight` with `ascender` in a field `fieldHeight`
    /// tall: the line's origin at 2 + (`fieldHeight` − 4 − `lineHeight`) / 2 on the nearest
    /// device pixel, the baseline `ascender` below it on the nearest pixel again. Fitted to the
    /// sampled baselines of 17 and 18 at every content size (3x), and to the 2x baselines at
    /// the large, extra-small and XXXL sizes (section 13.2).
    static func fontLineBaseline(fieldHeight: CGFloat, ascender: CGFloat, lineHeight: CGFloat, scale: CGFloat) -> CGFloat {
        func nearestPixel(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        let origin = nearestPixel(2 + (fieldHeight - 4 - lineHeight) / 2)
        return nearestPixel(origin + ascender)
    }

    /// Where UIKit puts the top of its placeholder label, from the field's top, at `scale`. The
    /// label is not the typed text's line: it is the line's height rounded up to whole pixels,
    /// centred in the text rectangle (the field less 2 pt above and below, each edge on the
    /// nearest pixel), and the offset inside that rectangle is rounded to the nearest pixel,
    /// a half away from zero. The label's height and the rectangle's differ by an odd number
    /// of pixels at most sizes, so the half decides, and UIKit's own arithmetic settles it:
    /// the steps below are its steps in its order, in the same double precision, and give all
    /// 732 half-pixel cases of a sweep of the field's height (the twelve content sizes, 61
    /// heights each) at 3x under Arabic, and at 2x under Arabic and English (17.5; section
    /// 14.6 of the parity host's MEASUREMENTS.md, cause 8). A label taller than the rectangle
    /// has a negative offset, which rounds up, away from zero, too.
    static func placeholderLabelOrigin(fieldHeight: CGFloat, lineHeight: CGFloat, scale: CGFloat) -> CGFloat {
        func nearestPixel(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        let field = nearestPixel(fieldHeight)
        let top = nearestPixel(2)
        let bottom = nearestPixel(2 + (field - 4))
        let label = (lineHeight * scale).rounded(.up) / scale
        let offset = ((bottom - top - label) / 2 * scale).rounded()
        return ((2 * scale).rounded() + offset) / scale
    }

    /// The placeholder's baseline, from the field's top: `ascender` below the label's top
    /// (`placeholderLabelOrigin`), on the nearest pixel. It is the sampled baseline of 17 and
    /// 18 at every content size (3x) and of 17 at 2x, and the baseline UIKit's label has under
    /// Arabic at the twelve sizes at 2x and at 3x.
    static func placeholderLabelBaseline(fieldHeight: CGFloat, ascender: CGFloat, lineHeight: CGFloat, scale: CGFloat) -> CGFloat {
        let origin = placeholderLabelOrigin(fieldHeight: fieldHeight, lineHeight: lineHeight, scale: scale)
        return ((origin + ascender) * scale).rounded() / scale
    }

    /// Where UIKit puts the top of a token's label, from the field's top, at `scale`. The line's
    /// origin is on a pixel (as in `fontLineBaseline`) and the baseline `ascender` below it,
    /// not rounded; the token hangs from the baseline by the ascender rounded up to a whole
    /// pixel, unless the baseline rounds up to a pixel itself, where it hangs from that one
    /// and so stands at the line's origin. The token is therefore off the pixel grid wherever
    /// less than half a pixel of the ascender is left over a whole one: at 2x at the large
    /// size (the label's top at 7.6865 pt, 0.627 px above the origin, on the 17.5 iPad) and at
    /// 3x at XL and AX2 to AX5.
    ///
    /// The rule gives every sampled `tokenTop` of 17, 18, 26 and 27 at the twelve content
    /// sizes (3x, with the label `tokenLabelTop` inside the token) and the 2x places measured
    /// on 17.5 and 27.0 (section 14 of the parity host's MEASUREMENTS.md).
    static func tokenLabelTop(fieldHeight: CGFloat, ascender: CGFloat, lineHeight: CGFloat, scale: CGFloat) -> CGFloat {
        func nearestPixel(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        let origin = nearestPixel(2 + (fieldHeight - 4 - lineHeight) / 2)
        let baseline = origin + ascender
        return max(baseline, nearestPixel(baseline)) - Self.pixelCeiling(ascender, scale: scale)
    }

    /// `value` rounded up to a whole device pixel; a value within a thousandth of a pixel
    /// above a pixel is on it (floating-point noise).
    static func pixelCeiling(_ value: CGFloat, scale: CGFloat) -> CGFloat {
        (value * scale - 0.001).rounded(.up) / scale
    }

    /// Where a token stands at `scale` and how tall it is: UIKit's rule on the system font's
    /// own line (`line`), or the sampled place while the line or the scale is not known.
    ///
    /// Under a language whose text style has a taller line (`growth`, Arabic) the token is as
    /// tall as that line and stands where the same rule puts it on that line (`styleLine`, the
    /// body style's line from CoreText where it is the one laid out, `laidOutStyleLine`).
    /// UIKit's Arabic body line has a baseline that rounds up to a pixel at the extra-small and
    /// large sizes at 2x and 3x and at XXXL at 2x (ascenders 13.97, 16.89 and 22.80 pt on
    /// 17.5), and the token stands at the line's origin there; at XXXL at 3x it does not, and
    /// the token is 0.2 pt above the origin, as at AX5 at 2x (0.28 pt).
    ///
    /// Without the style's line the token stands at the origin of the line the probes read:
    /// whether the baseline rounds up takes the ascender to a hundredth of a point, and layout
    /// knows the line to a pixel (at 2x the probes read the Arabic baseline 1.0 pt below the
    /// English one where UIKit's is 0.71).
    static func tokenPlace(
        _ metrics: ZTronSearchFieldMetrics, line: (ascender: CGFloat, height: CGFloat)?, growth: ZTronLineProbe,
        labelHeight: CGFloat?, labelRise: CGFloat, scale: CGFloat, styleLine: (ascender: CGFloat, height: CGFloat)? = nil
    ) -> ZTronTokenPlace {
        guard let line, scale > 0 else {
            let height = metrics.tokenHeight(forLabelHeight: labelHeight)
            return ZTronTokenPlace(
                top: metrics.tokenTop(forLabelHeight: labelHeight), height: height,
                labelOffset: labelRise - (height - metrics.tokenHeight) / 2, scale: 0
            )
        }
        let grown = isGrown(growth)
        let style = grown ? styleLine : nil
        let lineHeight = style?.height ?? line.height + growth.height
        let label = pixelCeiling(lineHeight, scale: scale)
        let labelTop: CGFloat
        if let style {
            labelTop = tokenLabelTop(fieldHeight: metrics.fieldHeight, ascender: style.ascender, lineHeight: style.height, scale: scale)
        } else if grown {
            labelTop = ((2 + (metrics.fieldHeight - 4 - lineHeight) / 2) * scale).rounded() / scale
        } else {
            labelTop = tokenLabelTop(fieldHeight: metrics.fieldHeight, ascender: line.ascender, lineHeight: lineHeight, scale: scale)
        }
        return ZTronTokenPlace(
            top: labelTop - metrics.tokenLabelTop,
            height: label + 2 * metrics.tokenLabelTop,
            // The label is drawn on the system font's own line, centred in the token: under a
            // taller line it keeps that line's baseline, which sits by its ascender.
            labelOffset: growth.baseline - (label - pixelCeiling(line.height, scale: scale)) / 2, scale: scale,
            labelLineTop: style.map { metrics.tokenLabelTop + labelLineDrop(ascender: $0.ascender, drawnAscender: line.ascender, scale: scale) }
        )
    }

    /// How far below the top of a token's label the line it is drawn on starts, where the
    /// label's own line (`ascender`) is taller than the drawn one (`drawnAscender`, the system
    /// font's). UIKit's label draws its baseline its ascender below its top, on the nearest
    /// device pixel: 157 px for the 156.65 px of the Arabic body line at AX5 at 3x and 151 for
    /// the system line's 151.39, at each of the twelve content sizes under both (17.5 at 3x,
    /// section 14.6 of the parity host's MEASUREMENTS.md, cause 11). The drawn line's baseline
    /// is its own ascender below its top on the nearest pixel too, so it starts the difference
    /// of the two below the label's top: whole pixels, 2 to 6 at 3x.
    static func labelLineDrop(ascender: CGFloat, drawnAscender: CGFloat, scale: CGFloat) -> CGFloat {
        guard scale > 0 else { return 0 }
        return ((ascender * scale).rounded() - (drawnAscender * scale).rounded()) / scale
    }

    private func tokenPlace(_ metrics: ZTronSearchFieldMetrics) -> ZTronTokenPlace {
        let line = ZTronTextAdvance.line(size: metrics.fontSize)
        return Self.tokenPlace(
            metrics, line: line, growth: textLineGrowth, labelHeight: tokenLabelHeight, labelRise: tokenLabelRise, scale: displayScale,
            styleLine: line.flatMap {
                Self.laidOutStyleLine(style: bodyStyleLine(metrics), system: $0, growth: textLineGrowth, scale: displayScale)
            }
        )
    }

    /// Lines laid out in the field's environment and never shown: a token label's, whose
    /// height the tokens follow (`ZTronSearchFieldMetrics.tokenHeight(forLabelHeight:)`), and
    /// the text's, in the field's language and in the sampled one (English), whose difference
    /// moves the baseline.
    ///
    /// The reference's labels use the body text style, and a text-style font takes its line
    /// from the user's preferred language: under Arabic the body font's line is 22.33 pt at
    /// the default size (ascender 16.85, descender 5.44) where the English one is 20.33, and the
    /// reference's tokens and text stand on it, even in a host that declares no Arabic and
    /// shows English strings (C1-s04-ui-09). A font of a fixed size keeps the English line
    /// (measured on iOS 18.6, in UIKit and in SwiftUI alike; `typesettingLanguage` and the
    /// environment's locale change neither). The field draws at the sampled point sizes, so
    /// it measures the body style's line here, at the environment's Dynamic Type size, and
    /// lays its tokens and baseline out on it.
    private func lineProbes(_ metrics: ZTronSearchFieldMetrics) -> some View {
        ZStack {
            Self.lineProbe(.tokenLabel, font: .body)
            Self.lineProbe(.text, font: .body)
            Self.lineProbe(.sampledText, font: textFont(metrics))
        }
        .hidden()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// A line and, at its baseline, a mark of no size: where the mark is, is the baseline.
    private static func lineProbe(_ id: ZTronLineProbe.ID, font: Font) -> some View {
        let space = "ztron.search.lineProbe"
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: "Maps")
                .font(font)
                .lineLimit(1)
                .fixedSize()
            Color.clear
                .frame(width: 0, height: 0)
                .background(GeometryReader { mark in
                    Color.clear.preference(
                        key: ZTronLineProbesKey.self, value: [id: ZTronLineProbe(baseline: mark.frame(in: .named(space)).minY)]
                    )
                })
        }
        .background(GeometryReader { line in
            Color.clear.preference(key: ZTronLineProbesKey.self, value: [id: ZTronLineProbe(height: line.size.height)])
        })
        .coordinateSpace(name: space)
    }

    // MARK: Layout

    private var selection: Set<UUID> {
        externalSelection?.wrappedValue ?? ownSelection
    }

    private var isNative: Bool { configuration.style == .native }

    private var hasContent: Bool { !text.isEmpty || !tokens.isEmpty }

    /// The direction the row of tokens and text runs in: that of the text's paragraph. The
    /// reference lays its content out as one paragraph, tokens first. Text the host sets
    /// (`text =`) takes its natural direction, from its first strong character: under a
    /// right-to-left interface, Latin text puts the tokens on the left of it, and the row stays
    /// against its edge (`[Maps] harbor`). Text the user types takes the direction of the
    /// keyboard it is typed on (`map [Maps]` on the Arabic keyboard), which the field cannot
    /// read and takes to be the interface's, except for a paragraph begun in an empty field
    /// on a major where it follows the keyboard (iOS 18): that one takes the direction of its
    /// own first strong character, which is the keyboard's for a keyboard that types its own
    /// script. Each token is still drawn in the interface's direction.
    private var rowDirection: LayoutDirection {
        hostTextDirection ?? typedRowDirection ?? layoutDirection
    }

    /// The typed paragraph's direction while it is the field's only content.
    private var typedRowDirection: LayoutDirection? {
        guard metrics.typedParagraphFollowsKeyboard, tokens.isEmpty, !text.isEmpty else { return nil }
        return typedParagraphDirection
    }

    /// The edge of the text area the content stands against: the interface's leading edge,
    /// except under a right-to-left interface on a major that puts it on the left (iOS 26).
    /// The placeholder stays at the leading edge (iOS 27.0 shows "Search" against the glyph).
    ///
    /// On iOS 17 and 18 a token deleted with the delete key under a right-to-left interface
    /// moves what is left against the left edge, still in right-to-left order (the caret
    /// stands left of the remaining token), until the host sets the content again or the
    /// field is emptied: recorded by the `backspace-delete` cells on 17.5 and 18.6.
    private func contentEdge(_ metrics: ZTronSearchFieldMetrics) -> ZTronSearchFieldEdge {
        guard layoutDirection == .rightToLeft else { return .left }
        guard hasContent else { return .right }
        if deletionMovedContentLeft { return .left }
        // A left-to-right paragraph typed into the empty field stands at its natural edge (iOS 18).
        if typedRowDirection == .leftToRight { return .left }
        return metrics.rightToLeftContentAlignment
    }

    /// Whether the row starts at the edge the content stands against, so that the empty part
    /// of the area follows the end of the text; otherwise it lies before the row's start.
    private func rowStartsAtContentEdge(_ metrics: ZTronSearchFieldMetrics) -> Bool {
        (rowDirection == .leftToRight) == (contentEdge(metrics) == .left)
    }

    private var showsCancelButton: Bool {
        configuration.cancelButtonMode == .automatic && core.isEditing
    }

    private var showsClearButton: Bool {
        guard hasContent else { return false }
        switch configuration.clearButtonMode {
        case .never: return false
        case .whileEditing: return core.isEditing
        case .unlessEditing: return !core.isEditing
        case .always: return true
        }
    }

    private var showsGlyph: Bool {
        Self.glyphIsVisible(showsGlyphWithContent: metrics.showsGlyphWithContent, hasContent: hasContent, isEditing: core.isEditing)
    }

    /// Whether the search glyph is drawn. At the largest content sizes UIKit hides it once the
    /// field holds tokens or text, and gives its room to the content; it keeps the glyph's
    /// view, and the glyph stays an element of its accessibility tree. So does the clone's: a
    /// glyph that is not drawn is still laid out, transparent, outside the layout metrics (D66).
    ///
    /// At those sizes UIKit hides it while the field is edited too, empty or not, and the
    /// placeholder then starts where content does (AX5 on 17.5, 18.6 and 27.0, iPhone 15 and
    /// iPad (10th generation): the "focused" checkpoint of an empty field; the glyph is back
    /// once the field is left empty). The sizes are the ones the sample found the glyph hidden
    /// with content at, AX1 to AX5; with focus alone only AX5 was looked at.
    static func glyphIsVisible(showsGlyphWithContent: Bool, hasContent: Bool, isEditing: Bool) -> Bool {
        showsGlyphWithContent || !(hasContent || isEditing)
    }

    /// Where the row of tokens and text starts: where content does once there is content, or
    /// once the glyph is not drawn (an empty field edited at the largest content sizes: its
    /// placeholder moves into the glyph's room); where the placeholder does otherwise.
    static func rowLeading(_ metrics: ZTronSearchFieldMetrics, hasContent: Bool, glyphIsVisible: Bool) -> CGFloat {
        hasContent || !glyphIsVisible ? metrics.contentLeading : metrics.textLeading
    }

    /// The rounded box: background, text area, glyph, tokens and clear button, each placed from
    /// the field's own edges so that the layout mirrors under a right-to-left direction.
    ///
    /// The row of tokens and text is laid out twice, once to show the input and once to show
    /// the tokens, so that the views come in the order the reference lists its accessibility
    /// elements in: the field, the glyph, the tokens, the clear button.
    private func field(_ metrics: ZTronSearchFieldMetrics) -> some View {
        background(metrics)
            .frame(height: metrics.fieldHeight)
            .zTronPart(.field)
            .overlay { fieldTouchArea }
            .overlay(alignment: .topLeading) { content(metrics, showing: .input) }
            .overlay(alignment: .topLeading) { glyph(metrics, drawn: showsGlyph) }
            .overlay {
                if showsClearButton { clearTouchArea(metrics) }
            }
            .overlay(alignment: .topLeading) { content(metrics, showing: .tokens) }
            .overlay(alignment: .topTrailing) {
                if showsClearButton { clearButton(metrics) }
            }
            .contentShape(Rectangle())
            .modifier(ZTronLocatedTap(space: .named(fieldSpace)) { touched(at: $0, otherwise: .field) })
            .coordinateSpace(name: fieldSpace)
            .onPreferenceChange(ZTronRowGeometryKey.self) { rowGeometry = $0 }
            .onPreferenceChange(ZTronTokenSlotsKey.self) { tokenSlots.frames = $0 }
            .onPreferenceChange(ZTronFirstTokenXKey.self) { firstTokenX = $0 }
            .accessibilityElement(children: .contain)
    }

    /// The field's own touch target, under the row: a touch that lands on no token, on the
    /// input or on the clear button is the field's. The field as a whole takes taps too, which
    /// is how a tap on the input reaches it; but SwiftUI gives a touch that is on none of a
    /// view's children to a child a few points away when there is just one such child, and a
    /// touch in the field's padding, up to 6 pt before the first token, selected that token
    /// where the reference places the caret at the start of the text (17.5, L and AX5; section
    /// 14.6 of the parity host's MEASUREMENTS.md, cause 14). With a child of its own under the
    /// touch, the field keeps it.
    private var fieldTouchArea: some View {
        Color.clear
            .contentShape(Rectangle())
            .modifier(ZTronLocatedTap(space: .named(fieldSpace)) { touched(at: $0, otherwise: .field) })
            .accessibilityHidden(true)
    }

    @ViewBuilder private func background(_ metrics: ZTronSearchFieldMetrics) -> some View {
        if isNative {
            if metrics.material == .glass, #available(iOS 26.0, macOS 26.0, *) {
                // The reference's field is a glass capsule (a glass group view over a backdrop):
                // the system's glass is the one thing that draws the same.
                Color.clear
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                    .fill(ZTronSearchColor.searchFieldFill.color)
            }
        } else {
            Color.clear
        }
    }

    /// The search glyph. Not drawn (`drawn == false`: the largest content sizes with content or
    /// while editing), it is still laid out and still an accessibility element, as the reference's, but no part of
    /// the layout metrics, since the reference records no frame for a glyph it hides (D66).
    private func glyph(_ metrics: ZTronSearchFieldMetrics, drawn: Bool) -> some View {
        let image = Image(systemName: "magnifyingglass")
            .font(textFont(metrics))
            .imageScale(metrics.glyphScale.imageScale)
            .foregroundColor(ZTronSearchColor.glyph.color)
            .frame(width: metrics.glyphWidth, height: metrics.glyphHeight)
        return Group {
            if drawn, let mask = glyphMask(metrics) {
                // What shows is the symbol as UIKit rasterises it (`ZTronSymbolRaster`); what
                // accessibility sees is the symbol itself, so the element (an image labelled
                // by the system, "Search") stays the reference's. A transparent symbol under a
                // hidden overlay does not: the overlay still shows as a second, unlabelled image.
                Image(decorative: mask, scale: displayScale)
                    .renderingMode(.template)
                    .foregroundColor(ZTronSearchColor.glyph.color)
                    .frame(width: metrics.glyphWidth, height: metrics.glyphHeight)
                    .accessibilityRepresentation { image }
                    .zTronPart(.glyph)
            } else if drawn {
                image.zTronPart(.glyph)
            } else {
                image.opacity(0).allowsHitTesting(false)
            }
        }
        .padding(.leading, isNative ? metrics.glyphLeading : 0)
        .padding(.top, metrics.glyphTop)
        .accessibilityIdentifier("magnifyingglass")
        .accessibilitySortPriority(ZTronAccessibilityOrder.glyph)
    }

    /// The glyph's mask as UIKit rasterises it (`ZTronSymbolRaster`), on the fill design at the
    /// content sizes other than L, on a screen whose scale the lengths were sampled at, without
    /// Bold Text. Measured on 18.6 (iPhone 15, light, left to right) at XS, XXXL and AX5, where
    /// SwiftUI's own drawing differs by ΔE 6.09, 7.09 and 7.37, and on 17.5 at 2x (iPad (10th
    /// generation), on its own table: the empty field at XS from ΔE 6.09 to 0.60, at XXXL from
    /// 22.71 to 0.59); at L SwiftUI's drawing matched the reference at both scales (0 px differ
    /// at 3x) and is kept. `nil`, and the symbol drawn by SwiftUI, before iOS 16 (no
    /// `ImageRenderer`), on the glass design, at L, on a screen scale the major was not sampled
    /// at (the mask is fitted to the glyph's box to the pixel, and the box of another scale is a
    /// fraction of a point off: 17.0 pt wide at 3x and 16.5 at 2x at XS) and under Bold Text (a
    /// weight the box was not sampled for): none of these was measured with the mask.
    private func glyphMask(_ metrics: ZTronSearchFieldMetrics) -> CGImage? {
        guard dynamicTypeSize != .large, metrics.material == .fill, legibilityWeight != .bold else { return nil }
        guard ZTronSearchFieldMetrics.isSampled(forMajorVersion: ZTronSearchFieldMetrics.runningMajorVersion, displayScale: displayScale) else { return nil }
        guard #available(iOS 16.0, macOS 13.0, *) else { return nil }
        return ZTronSymbolRaster.mask(for: ZTronSymbolRaster.Key(
            name: "magnifyingglass", pointSize: metrics.fontSize, weight: metrics.fontWeight, scale: metrics.glyphScale.imageScale,
            boxWidth: metrics.glyphWidth, boxHeight: metrics.glyphHeight, displayScale: displayScale,
            layoutDirection: layoutDirection, legibilityWeight: legibilityWeight
        ))
    }

    private func clearButton(_ metrics: ZTronSearchFieldMetrics) -> some View {
        Button {
            perform { $0.clear(policies: policies) }
        } label: {
            let symbol = Image(systemName: "xmark.circle.fill")
                .font(textFont(metrics))
                .imageScale(metrics.clearButtonScale.imageScale)
                .foregroundColor(ZTronSearchColor.clearGlyph.color)
                .frame(width: metrics.clearButtonWidth, height: metrics.clearButtonHeight)
            if let mask = clearSymbolMask(metrics) {
                // As the glyph: what shows is the symbol as UIKit rasterises it, what
                // accessibility sees is the symbol itself.
                Image(decorative: mask, scale: displayScale)
                    .renderingMode(.template)
                    .foregroundColor(ZTronSearchColor.clearGlyph.color)
                    .frame(width: metrics.clearButtonWidth, height: metrics.clearButtonHeight)
                    .accessibilityRepresentation { symbol }
            } else {
                symbol
            }
        }
        .buttonStyle(.plain)
        .zTronPart(.clearButton)
        .padding(.trailing, isNative ? metrics.clearButtonTrailing - Self.clearButtonShift(metrics, layoutDirection: layoutDirection, displayScale: displayScale) : 0)
        .padding(.top, metrics.clearButtonTop)
        .accessibilityLabel(ZTronSearchFieldStrings.clearText)
        // From iOS 18 a button made of a symbol is identified by the symbol's name; the
        // reference's clear button has no identifier.
        .accessibilityIdentifier("")
        .accessibilitySortPriority(ZTronAccessibilityOrder.clearButton)
    }

    /// The clear button's touch target beyond its symbol (`clearTouchRegion`), in front of the
    /// input and behind the tokens, as the reference's is.
    private func clearTouchArea(_ metrics: ZTronSearchFieldMetrics) -> some View {
        GeometryReader { field in
            let region = clearTouchRegion(metrics, fieldSize: field.size)
            ZStack {
                if !region.swallows.isEmpty {
                    Color.clear
                        .contentShape(ZTronRectangles(rectangles: region.swallows))
                        .modifier(ZTronLocatedTap(space: .named(fieldSpace)) { touched(at: $0, otherwise: .nothing) })
                }
                if !region.clears.isEmpty {
                    Color.clear
                        .contentShape(ZTronRectangles(rectangles: region.clears))
                        .modifier(ZTronLocatedTap(space: .named(fieldSpace)) { touched(at: $0, otherwise: .clear) })
                }
            }
        }
        // The rectangles are read left to right, whatever the interface's direction.
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    /// The clear button's touch region for the field as it stands, from the places the layout
    /// gives the button and the text area.
    private func clearTouchRegion(_ metrics: ZTronSearchFieldMetrics, fieldSize: CGSize) -> ZTronClearTouchRegion {
        let rightToLeft = layoutDirection == .rightToLeft
        let buttonTrailing = isNative
            ? metrics.clearButtonTrailing - Self.clearButtonShift(metrics, layoutDirection: layoutDirection, displayScale: displayScale)
            : 0
        let button = CGRect(
            x: rightToLeft ? buttonTrailing : fieldSize.width - buttonTrailing - metrics.clearButtonWidth,
            y: metrics.clearButtonTop, width: metrics.clearButtonWidth, height: metrics.clearButtonHeight
        )
        let padding = textAreaPadding(metrics)
        let textRect = CGRect(
            x: rightToLeft ? padding.trailing : padding.leading, y: Self.textRectInset,
            width: max(0, fieldSize.width - padding.leading - padding.trailing),
            height: max(0, fieldSize.height - 2 * Self.textRectInset)
        )
        return Self.clearTouchRegion(
            field: fieldSize, button: button, textRect: textRect, isEditing: core.isEditing, interfaceDirection: layoutDirection,
            stripSameInBothDirections: metrics.clearStripSameInBothDirections
        )
    }

    /// How far past its frame the clear button takes touches, on every side: UIKit's hit test
    /// gives the button every place up to 12.5 pt from its frame, at L (a 19.67 pt symbol) and
    /// at AX5 (49.33 pt) alike (17.5, iPhone 15; section 14.6 of the parity host's
    /// MEASUREMENTS.md, cause 15).
    static var clearTouchOutset: CGFloat { 12.5 }

    /// How far the reference's text rectangle stands from the field's top and bottom: 2 pt at
    /// L (a 36 pt field) and at AX5 (101.33 pt) on 17.5.
    static var textRectInset: CGFloat { 2 }

    /// How wide the strip at the field's right end is that belongs to the clear button under a
    /// left-to-right interface: 15 % of the field's width, and no more than 48 pt. UIKit's hit
    /// test on 17.5 finds the button from 48.00 pt before the field's right edge in a field of
    /// 377 pt (iPhone 15, XS to AX5) and of 359 pt (iPhone SE), from 46.75 to 47.00 pt before
    /// it in the 313 pt field beside a Cancel button (46.95 by the rule) and from 44.25 to
    /// 44.50 pt in the SE's of 295 pt (44.25).
    static func clearTouchStripWidth(fieldWidth: CGFloat) -> CGFloat {
        min(48, 0.15 * fieldWidth)
    }

    /// Where a touch is the clear button's while the button shows, in the field's own
    /// coordinates read left to right. `button` is the button's frame and `textRect` the text
    /// area less `textRectInset` at its top and bottom, in the same coordinates.
    ///
    /// The reference's button takes touches well beyond its symbol (UIKit's own hit test
    /// sampled every 0.25 pt on 17.5, 18.6 and 27.0, and touches on 17.5; section 14.6 of the
    /// parity host's MEASUREMENTS.md, cause 15):
    ///
    /// - around its frame, `clearTouchOutset` on every side, no further than the field's
    ///   edges. While the field is editing, the text rectangle is in front of this part: a
    ///   touch there is the text's. A token's slot is in front of it always;
    /// - on a strip at the field's right end, over the field's whole height, in front of the
    ///   text rectangle and behind the tokens. Under a left-to-right interface the strip is
    ///   `clearTouchStripWidth` wide, the button is in it, and a touch there clears. Under a
    ///   right-to-left one the button is at the other end, and a touch on the strip does
    ///   nothing at all: it reaches the button and ends outside it, so that nothing is
    ///   cleared, no editing begins and nothing is selected. That strip runs from the text
    ///   rectangle's right edge to the field's on iOS 17 and 18, and is the left-to-right one
    ///   from iOS 26 (`stripSameInBothDirections`).
    static func clearTouchRegion(
        field: CGSize, button: CGRect, textRect: CGRect, isEditing: Bool, interfaceDirection: LayoutDirection,
        stripSameInBothDirections: Bool = false
    ) -> ZTronClearTouchRegion {
        let bounds = CGRect(origin: .zero, size: field)
        var region = ZTronClearTouchRegion()
        let around = button.insetBy(dx: -clearTouchOutset, dy: -clearTouchOutset).intersection(bounds)
        if !around.isNull, !around.isEmpty {
            region.clears = isEditing ? ZTronClearTouchRegion.parts(of: around, outside: textRect) : [around]
        }
        let rightToLeft = interfaceDirection == .rightToLeft
        let left = rightToLeft && !stripSameInBothDirections
            ? textRect.maxX
            : field.width - clearTouchStripWidth(fieldWidth: field.width)
        let strip = CGRect(x: left, y: 0, width: field.width - left, height: field.height).intersection(bounds)
        guard !strip.isNull, !strip.isEmpty else { return region }
        if rightToLeft {
            region.swallows = [strip]
        } else {
            region.clears.append(strip)
        }
        return region
    }

    /// The clear symbol's mask as UIKit rasterises it (`ZTronSymbolRaster`, the X erased from
    /// the disc), where the glyph's mask is used (`glyphMask`): the content sizes other than L
    /// on the fill design, on a sampled screen scale, without Bold Text. At L SwiftUI's own
    /// drawing matched the reference (0 px differ at 3x on 18.6) and is kept.
    private func clearSymbolMask(_ metrics: ZTronSearchFieldMetrics) -> CGImage? {
        guard dynamicTypeSize != .large, metrics.material == .fill, legibilityWeight != .bold else { return nil }
        guard ZTronSearchFieldMetrics.isSampled(forMajorVersion: ZTronSearchFieldMetrics.runningMajorVersion, displayScale: displayScale) else { return nil }
        guard #available(iOS 16.0, macOS 13.0, *) else { return nil }
        return ZTronSymbolRaster.mask(for: ZTronSymbolRaster.Key(
            name: "xmark.circle.fill", pointSize: metrics.fontSize, weight: metrics.fontWeight, scale: metrics.clearButtonScale.imageScale,
            boxWidth: metrics.clearButtonWidth, boxHeight: metrics.clearButtonHeight, displayScale: displayScale,
            layoutDirection: layoutDirection, legibilityWeight: legibilityWeight, erasesPrimaryLayer: true
        ))
    }

    /// The Cancel button. The reference's is a system button whose title sits in a label of
    /// its own: as wide as the title rounded up to whole points, and placed where the bar
    /// puts it, which is not the middle of the button. From iOS 26 it is a glass circle with
    /// an xmark instead (`cancelIsSymbol`).
    @ViewBuilder private func cancelButton(_ metrics: ZTronSearchFieldMetrics) -> some View {
        if metrics.cancelIsSymbol {
            cancelSymbolButton(metrics)
        } else {
            cancelTitleButton(metrics)
        }
    }

    /// The iOS 26 Cancel button, as the reference's hierarchy shows it (iOS 27.0): a 44 pt
    /// glass circle (the sampled height) with the xmark at the body size, medium
    /// weight and large scale, drawn in the label color through the glass's vibrancy, and
    /// called "Close" for assistive technologies.
    private func cancelSymbolButton(_ metrics: ZTronSearchFieldMetrics) -> some View {
        Button {
            perform { $0.cancel(policies: policies) }
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: metrics.cancelFontSize, weight: metrics.cancelFontWeight == .bold ? .bold : .medium))
                .imageScale(.large)
                .modifier(ZTronCancelSymbolInk(overGlass: drawsLightGlassVibrancy(metrics)))
                .offset(x: Self.cancelSymbolOffset(
                    metrics, layoutDirection: layoutDirection, contentSize: dynamicTypeSize,
                    boldText: legibilityWeight == .bold, displayScale: displayScale
                ))
                // A circle: the sampled width is the sampled height (44 by 44 on iOS 26 and 27).
                .frame(width: metrics.cancelButtonHeight, height: metrics.cancelButtonHeight)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .background(cancelSymbolBackground(metrics))
        .zTronPart(.cancelButton)
        .accessibilityLabel(ZTronSearchFieldStrings.close)
        .accessibilityIdentifier("")
        .padding(.leading, metrics.cancelButtonSpacing)
        .padding(.top, metrics.cancelButtonTop)
    }

    @ViewBuilder private func cancelSymbolBackground(_ metrics: ZTronSearchFieldMetrics) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            Color.clear.glassEffect(.regular.interactive(), in: Circle())
        } else {
            Circle().fill(ZTronSearchColor.searchFieldFill.color)
        }
    }

    private func cancelTitleButton(_ metrics: ZTronSearchFieldMetrics) -> some View {
        Button {
            perform { $0.cancel(policies: policies) }
        } label: {
            ZTronSearchFieldStrings.cancel
                .font(.system(size: metrics.cancelFontSize, weight: metrics.cancelFontWeight))
                .lineLimit(1)
                .multilineTextAlignment(Self.titleLineEdge(layoutDirection).text)
                .fixedSize()
                .background(GeometryReader { title in
                    Color.clear.preference(key: ZTronCancelTitleWidthKey.self, value: title.size.width)
                })
                .frame(
                    width: cancelTitleWidth > 0 ? cancelTitleWidth.rounded(.up) : nil,
                    alignment: Self.titleLineEdge(layoutDirection).frame
                )
                .frame(height: metrics.cancelTitleHeight)
                .padding(.top, metrics.cancelTitleTop - metrics.cancelButtonTop)
                .frame(height: metrics.cancelButtonHeight, alignment: .top)
        }
        .buttonStyle(.plain)
        .foregroundColor(.accentColor)
        .onPreferenceChange(ZTronCancelTitleWidthKey.self) { cancelTitleWidth = $0 }
        .zTronPart(.cancelButton)
        .padding(.leading, metrics.cancelButtonSpacing)
        .padding(.top, metrics.cancelButtonTop)
    }

    /// Where a button's title line stands in its box, as UIKit's buttons set it: at the box's
    /// left edge under both layout directions. The box is the line's width rounded up to whole
    /// points, and a right-to-left line is narrower by a fraction of a pixel. A plain label,
    /// and SwiftUI's text, end such a line at the right edge instead, which put every glyph
    /// that the fraction takes over a pixel boundary one pixel right of the reference's: the
    /// "غ" of the Arabic Cancel title on 17.5 (29.8911 pt in a 30 pt box, 0.218 px at 2x, and
    /// the medial ain at 23.956 px; X8, section 14.6 of the parity host's MEASUREMENTS.md).
    /// The text's alignment places the line in the text's own box, the frame's the text in
    /// the title's.
    static func titleLineEdge(_ direction: LayoutDirection) -> (text: TextAlignment, frame: Alignment) {
        direction == .rightToLeft ? (.trailing, .trailing) : (.leading, .leading)
    }

    /// Which part of the row a copy of it shows; the other part only takes its place.
    private enum RowPart {
        case input
        case tokens
    }

    /// The text area: tokens, then the text input, in one row. While the field is editing, a
    /// row wider than the area shows its end, where the caret is. While it is not, the row
    /// shows from its left end, as the reference's does: its start under a left-to-right
    /// layout, its end under a right-to-left one. A token cut by an edge of the area fades
    /// out toward it.
    private func content(_ metrics: ZTronSearchFieldMetrics, showing part: RowPart) -> some View {
        let padding = textAreaPadding(metrics)
        // Against the left edge under a right-to-left interface, that edge is the trailing one.
        let contentAlignment: Alignment = layoutDirection == .rightToLeft && contentEdge(metrics) == .left ? .topTrailing : .topLeading
        // A row wider than the area shows where the caret is while editing, its left end or
        // its start otherwise; the frame's alignment is read in the interface's direction.
        let shownEdge = Self.shownEdge(
            metrics, isEditing: core.isEditing, rowDirection: rowDirection,
            caretAtRowStart: caretStandsAtRowStart(metrics)
        )
        let overflowAlignment: Alignment = (shownEdge == .right) == (layoutDirection == .leftToRight) ? .topTrailing : .topLeading
        // A Latin row under right to left keeps its text where SwiftUI puts it: only its tokens move.
        let pixelOffset = part == .tokens || rowDirection == .rightToLeft ? rowPixelOffset(metrics) : 0
        return GeometryReader { area in
            row(metrics, showing: part, areaWidth: area.size.width)
                .background(GeometryReader { row in
                    Color.clear.preference(
                        key: ZTronRowGeometryKey.self,
                        value: part == .tokens ? ZTronRowGeometry(area: area.frame(in: .global), row: row.frame(in: .global)) : nil
                    )
                })
                // After the row's geometry is read, so that it stays the laid-out place; the
                // first token, inside, adds the offset back (see `row`).
                .offset(x: pixelOffset)
                .frame(minWidth: area.size.width, alignment: contentAlignment)
                .fixedSize(horizontal: true, vertical: false)
                .frame(width: area.size.width, height: area.size.height, alignment: overflowAlignment)
                .clipped()
        }
        .coordinateSpace(name: textArea)
        .padding(.leading, padding.leading)
        .padding(.trailing, padding.trailing)
        .frame(height: metrics.fieldHeight)
    }

    /// How far the text area stands from the field's leading and trailing edges.
    private func textAreaPadding(_ metrics: ZTronSearchFieldMetrics) -> (leading: CGFloat, trailing: CGFloat) {
        let leading = Self.rowLeading(metrics, hasContent: hasContent, glyphIsVisible: showsGlyph)
        let trailing = showsClearButton ? metrics.textTrailingWithClearButton : metrics.textTrailing
        return (isNative ? leading : leading - metrics.glyphLeading, isNative ? trailing : trailing - metrics.clearButtonTrailing)
    }

    /// Which end of a row wider than the text area shows. While editing, the one with the
    /// caret: the paragraph's end, or its start where the caret stands there
    /// (`caretAfterOppositeRunAtRowStart`). Otherwise its left end, or from iOS 26 its start
    /// (`idleRowShowsStart`).
    static func shownEdge(
        _ metrics: ZTronSearchFieldMetrics, isEditing: Bool, rowDirection: LayoutDirection, caretAtRowStart: Bool
    ) -> ZTronSearchFieldEdge {
        let start: ZTronSearchFieldEdge = rowDirection == .leftToRight ? .left : .right
        let end: ZTronSearchFieldEdge = rowDirection == .leftToRight ? .right : .left
        if isEditing { return caretAtRowStart ? start : end }
        return metrics.idleRowShowsStart ? start : .left
    }

    /// The reference's caret stands at the row's start, next to the first token: Latin typed
    /// behind tokens under a right-to-left interface, on iOS 17 and 18 (measured with an x).
    /// Only that case is modelled: text with no right-to-left letter that ends in a Latin
    /// letter or a digit. A trailing space or punctuation mark takes the paragraph's direction
    /// (the bidirectional algorithm's rules N1 and N2), and right-to-left text before the Latin
    /// was not measured; in both the row shows its end, as elsewhere.
    private func caretStandsAtRowStart(_ metrics: ZTronSearchFieldMetrics) -> Bool {
        Self.caretStandsAtRowStart(metrics, interface: layoutDirection, rowDirection: rowDirection, hasTokens: !tokens.isEmpty, text: text)
    }

    static func caretStandsAtRowStart(
        _ metrics: ZTronSearchFieldMetrics, interface: LayoutDirection, rowDirection: LayoutDirection, hasTokens: Bool, text: String
    ) -> Bool {
        guard metrics.caretAfterOppositeRunAtRowStart, interface == .rightToLeft, rowDirection == .rightToLeft, hasTokens else { return false }
        guard let last = text.unicodeScalars.last, !text.unicodeScalars.contains(where: ZTronBidi.isRightToLeft) else { return false }
        let endsInLetterOrDigit = last.properties.numericType != nil || ZTronBidi.paragraphDirection(of: String(last)) == .leftToRight
        return endsInLetterOrDigit && ZTronBidi.paragraphDirection(of: text) == .leftToRight
    }

    private func row(_ metrics: ZTronSearchFieldMetrics, showing part: RowPart, areaWidth: CGFloat) -> some View {
        let interface = layoutDirection
        // The tokens' sub-pixel shift: whole pixels move the chip, which SwiftUI keeps on the
        // pixel grid; the rest moves its label and fill off it (see `tokenShape`).
        let shift = part == .tokens ? tokenSubpixelShift(metrics) : 0
        let wholePixels = (shift * displayScale).rounded() / displayScale
        // The row's own offset moves the chip's global frame too; adding it back reports the
        // laid-out place, which the offset is computed from (else the two chase each other).
        let rowOffset = rowPixelOffset(metrics)
        // The same in y: the chip is laid out on the pixel nearest to UIKit's place, and the
        // rest moves what is drawn in it.
        let place = tokenPlace(metrics)
        return rowStack(metrics, areaWidth: areaWidth) {
            ForEach(Array(tokens.enumerated()), id: \.element.id) { index, token in
                Group {
                    if part == .tokens {
                        tokenChip(
                            token, metrics, areaWidth: areaWidth,
                            slot: Self.tokenSlotInsets(
                                metrics, index: index, count: tokens.count, hasText: !text.isEmpty, rowDirection: rowDirection,
                                interfaceDirection: interface
                            ),
                            subpixelShift: shift - wholePixels, subpixelRise: place.fraction
                        )
                            .background(GeometryReader { chip in
                                Color.clear.preference(key: ZTronFirstTokenXKey.self, value: index == 0 ? chip.frame(in: .global).minX + rowOffset : nil)
                            })
                            .offset(x: wholePixels)
                            .accessibilitySortPriority(ZTronAccessibilityOrder.token(index))
                    } else {
                        tokenShape(token, metrics, areaWidth: areaWidth, isSelected: false).hidden()
                    }
                }
                .environment(\.layoutDirection, interface)
                .padding(.leading, index == 0 ? metrics.tokenLeadingInset - tokenShift(metrics) : metrics.tokenSpacing)
                .padding(.top, place.pixelTop)
            }
            input(metrics, isLive: part == .input, areaWidth: areaWidth)
        }
        .environment(\.layoutDirection, rowDirection)
    }

    /// Whether the row is laid out by `ZTronRowLayout`, which gives the content the room its
    /// own width calls for; before iOS 16 a stack lays it out with the sampled room.
    static var laysOutRowByRule: Bool {
        if #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) { return true }
        return false
    }

    /// The tokens and the input in one row, their tops on one line.
    @ViewBuilder
    private func rowStack<Row: View>(
        _ metrics: ZTronSearchFieldMetrics, areaWidth: CGFloat, @ViewBuilder content: () -> Row
    ) -> some View {
        if #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) {
            let mixed = layoutDirection == .rightToLeft && rowDirection == .leftToRight
            let scrollsToEnd = core.isEditing && !deletionMovedContentLeft
            let sampled = Self.roomAfterContent(
                metrics, hasText: !text.isEmpty, hasTokens: !tokens.isEmpty, scrollsToEnd: scrollsToEnd, mixedParagraph: mixed
            )
            let slot = Self.slotAfterContent(metrics, hasText: !text.isEmpty, hasTokens: !tokens.isEmpty, mixedParagraph: mixed)
            ZTronRowLayout(
                areaWidth: areaWidth, scrollsToEnd: scrollsToEnd && !mixed && hasContent, restingRoom: max(0, sampled - slot),
                inputTakesRemainingWidth: rowStartsAtContentEdge(metrics)
                    && Self.inputTakesRemainingWidth(layoutDirection: layoutDirection, canClampCaret: Self.canClampCaret),
                // The margins `row` gives its tokens, for a row of tokens alone.
                tokenMargins: text.isEmpty && !tokens.isEmpty
                    ? (first: metrics.tokenLeadingInset - tokenShift(metrics), spacing: metrics.tokenSpacing, scale: displayScale)
                    : nil
            ) { content() }
        } else {
            HStack(alignment: .top, spacing: 0) { content() }
        }
    }

    /// How far the row moves so that it stands where UIKit puts it on the pixel grid: under a
    /// right-to-left interface, with tokens, the content against the right edge, on a major
    /// that floors the row (`rightToLeftRowFloorsToPixels`), the first token's laid-out place
    /// rounded down to a device pixel, where SwiftUI draws it on the nearest one. UIKit sets the
    /// line's origin on a pixel and the token after the text's exact advance; the clone's row
    /// has the same fraction of a pixel throughout, so moving it by that fraction moves every
    /// element. On the iPad (10th generation) at 2x the first token is laid out at 700.33 pt,
    /// drawn at 700.5, where the reference's is at 700.0 less the text's sub-pixel shift
    /// (section 13.2 of the parity host's MEASUREMENTS.md, X4). A left-to-right (host-set Latin)
    /// row there moves its tokens only: its text already stands where the reference's does. A
    /// row a deletion moved against the left edge keeps SwiftUI's rounding, which matches the
    /// reference there (17.5 and 18.6 `backspace-delete`, 2026-12-15). At 3x the row lies on
    /// the grid: nothing moves.
    ///
    /// Under a right-to-left layout a positive offset moves a view to the left.
    private func rowPixelOffset(_ metrics: ZTronSearchFieldMetrics) -> CGFloat {
        Self.rowPixelOffset(
            metrics, interface: layoutDirection, contentEdge: contentEdge(metrics), hasTokens: !tokens.isEmpty,
            firstTokenX: firstTokenX, scale: displayScale
        )
    }

    static func rowPixelOffset(
        _ metrics: ZTronSearchFieldMetrics, interface: LayoutDirection, contentEdge: ZTronSearchFieldEdge, hasTokens: Bool,
        firstTokenX: CGFloat?, scale: CGFloat
    ) -> CGFloat {
        guard metrics.rightToLeftRowFloorsToPixels, interface == .rightToLeft, contentEdge == .right, hasTokens,
              let x = firstTokenX, scale > 0 else { return 0 }
        // Laid-out places carry floating-point noise (700.3333333333334): a place within a
        // hundredth of a pixel above a pixel is on it.
        let pixels = x * scale
        let phase = pixels - (pixels + 0.01).rounded(.down)
        return phase > 0.01 ? phase / scale : 0
    }

    /// The text input. A SwiftUI `TextField` takes whatever width it is offered, so a hidden
    /// copy of what it shows gives it the least width it needs: the text, or the placeholder
    /// while there is none. It takes what is left of the text area beyond that, as the
    /// reference's editor does, so that a touch past the end of the text places the caret
    /// there (`inputTakesRemainingWidth`). Its vertical place is the sampled baseline, not a
    /// guess at the input's own height.
    ///
    /// The input always holds the sentinel, so its own placeholder never shows: the visible
    /// placeholder is text drawn over it, on its own baseline (`placeholderBaseline`, the
    /// text's wherever UIKit's two rules agree). The input still carries the prompt, which is
    /// what assistive technologies read as its placeholder.
    ///
    /// Text that an edge of the text area cuts while the field is not editing fades out toward
    /// that edge, as a cut token does (`fadesCutText`): a copy of the text is drawn with the
    /// fade, and the input's own text is not drawn meanwhile. The input stays where it is,
    /// so a touch on the text still lands on it.
    /// How far the input's text field reaches past the input's frame, on its trailing side.
    ///
    /// UIKit's text field edits in an editor whose content is a whole number of points wide,
    /// rounded up (section 14.6 of `ParityHost/MEASUREMENTS.md`, cause 13), and where the
    /// field is narrower than that the editor scrolls its own text to keep the caret in sight.
    /// The input's frame ends where the row ends, which is up to a point short of the text's
    /// own whole point: at AX5 at 3x, "map" after a token beside the Cancel button had a frame
    /// of 99.67 pt for an editor 100 pt wide, and stood one pixel left of the reference's. A
    /// point more is always enough; nothing is drawn in it, and the text keeps its start.
    static var inputEditorSlack: CGFloat { 1 }

    private func input(_ metrics: ZTronSearchFieldMetrics, isLive: Bool, areaWidth: CGFloat) -> some View {
        let showsPlaceholder = !hasContent
        let mixedParagraph = layoutDirection == .rightToLeft && rowDirection == .leftToRight
        // Where the row's layout adds the room after the content, the input's own part of it
        // is the last token's slot, which belongs to the content.
        let room = Self.laysOutRowByRule
            ? Self.slotAfterContent(metrics, hasText: !text.isEmpty, hasTokens: !tokens.isEmpty, mixedParagraph: mixedParagraph)
            : Self.roomAfterContent(
                metrics, hasText: !text.isEmpty, hasTokens: !tokens.isEmpty,
                scrollsToEnd: core.isEditing && !deletionMovedContentLeft, mixedParagraph: mixedParagraph
            )
        let spacing: CGFloat = (tokens.isEmpty || text.isEmpty ? 0 : metrics.tokenTextSpacing) + tokenShift(metrics)
        // Where the row does not start at the content's edge, the empty part of the area is on
        // the tokens' side, not the text's: a touch there is the field's, which puts the caret
        // at the start.
        let takesRemainingWidth = rowStartsAtContentEdge(metrics)
            && Self.inputTakesRemainingWidth(layoutDirection: layoutDirection, canClampCaret: Self.canClampCaret)
        let baseline = textBaseline(metrics)
        let placeholderBaseline = placeholderBaseline(metrics)
        let shown = text
        let place = (showsPlaceholder ? promptText : Text(verbatim: shown))
            .font(textFont(metrics))
            .lineLimit(1)
            .fixedSize()
            .background(GeometryReader { laidOut in
                let frame = laidOut.frame(in: .named(textArea))
                Color.clear.preference(
                    key: ZTronPlacedTextKey.self,
                    value: showsPlaceholder ? nil : ZTronPlacedText(
                        text: shown, width: laidOut.size.width,
                        isCut: Self.isCut(from: frame.minX, to: frame.maxX, areaWidth: areaWidth)
                    )
                )
            })
            .hidden()
            .padding(.trailing, room)
            // The row's layout offers the input its width, room included; a stack offers what
            // the tokens leave, which the input takes only where a touch there is its own.
            .frame(maxWidth: Self.laysOutRowByRule || takesRemainingWidth ? .infinity : nil, alignment: .topLeading)
            .frame(height: metrics.fieldHeight, alignment: .top)
        let fades = Self.fadesCutText(isEditing: core.isEditing, text: shown, placed: placedText)
        return Group {
            if isLive {
                place
                    .overlay(alignment: .topLeading) {
                        textField(metrics, drawsText: !fades)
                            .padding(.trailing, -Self.inputEditorSlack)
                            .alignmentGuide(.top) { $0[.firstTextBaseline] - baseline }
                            .allowsHitTesting(inputTakesTouches)
                    }
                    .overlay(alignment: .topLeading) {
                        // Always there, empty and clear while nothing fades: a view inside a
                        // condition loses its alignment guide (iOS 17.5: the copy stood at the
                        // field's top, 56 px above its line at AX5 at 3x), and the placeholder
                        // below is kept the same way.
                        Text(verbatim: fades ? shown : "")
                            .font(textFont(metrics))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                            .fixedSize()
                            .allowsHitTesting(false)
                            .accessibilityRepresentation { EmptyView() }
                            .mask(edgeFade(metrics, areaWidth: areaWidth))
                            .opacity(fades ? 1 : 0)
                            .alignmentGuide(.top) { $0[.firstTextBaseline] - baseline }
                    }
                    .overlay(alignment: .topLeading) {
                        placeholder(metrics)
                            .opacity(showsPlaceholder ? 1 : 0)
                            .alignmentGuide(.top) { $0[.firstTextBaseline] - placeholderBaseline }
                    }
                    .overlay(editingGate)
            } else {
                place
            }
        }
        .padding(.leading, spacing)
    }

    /// How far the tokens stand from where a mirror of the sampled (left-to-right) layout puts
    /// them, toward the right, under a right-to-left interface. The reference puts each token
    /// in a slot whose insets are physical and follow the interface's direction, whatever the
    /// paragraph's: `tokenLeadingInset` (L) on its left and `tokenSpacing` − L (S − L) on its
    /// right, and where text follows the token the slot grows by `tokenTextSpacing` − (S − L)
    /// on the interface's trailing side, the left. Measured on 17.5 and 18.6 at the large size:
    /// the first token at x 272.92 where the mirror gives 272.67 (a right-to-left row,
    /// `map [Maps]`; 273.00 before the typed text's rounding, `tokenSubpixelShift`), and 3.00 pt before and 1.33 pt after the token in a host-set Latin
    /// paragraph (`[Maps] harbor`); 27.0 shows the same ⅓ pt against the left edge.
    ///
    /// The row's first token gives the shift up on its leading side and the input takes it
    /// on its own, so the row keeps its width and the text stays where the mirror puts it.
    private func tokenShift(_ metrics: ZTronSearchFieldMetrics) -> CGFloat {
        Self.tokenShift(metrics, rowDirection: rowDirection, interfaceDirection: layoutDirection, hasTokens: !tokens.isEmpty)
    }

    static func tokenShift(
        _ metrics: ZTronSearchFieldMetrics, rowDirection: LayoutDirection, interfaceDirection: LayoutDirection, hasTokens: Bool
    ) -> CGFloat {
        guard interfaceDirection == .rightToLeft, hasTokens else { return 0 }
        let right = metrics.tokenSpacing - metrics.tokenLeadingInset
        let left = metrics.tokenTextSpacing + 2 * metrics.tokenLeadingInset - metrics.tokenSpacing
        // The row starts on the token's right in a right-to-left paragraph, on its left in a
        // left-to-right one.
        return metrics.tokenLeadingInset - (rowDirection == .rightToLeft ? right : left)
    }

    /// How far the tokens move, in their own (the interface's) direction, to stand where the
    /// reference puts them after typed text in a right-to-left row: at the text's advance as
    /// CoreText sets it (17.5 and 18.6: "map" 33.2529 pt, "x" 8.4834 pt), where the input here
    /// is as wide as its hidden copy of the text, which SwiftUI lays out to whole pixels
    /// (33.3333 and 8.6667 pt). The tokens stand that much further from the text's start, so
    /// they move back by the difference: 0.0804 pt in `type`, 0.1833 pt in `token-overflow`.
    ///
    /// SwiftUI keeps views on the pixel grid (`offset`, padding, alignment, `position`), so
    /// the fraction is drawn as UIKit draws a token at a fractional x, measured in the parity
    /// host on 17.5 (experiment A): the label moved by the fraction (`transformEffect`, which
    /// Core Animation resamples as it resamples the reference's label), the icon on the
    /// nearest pixel, and the fill moved by the fraction without edge antialiasing (UIKit's
    /// token layer has none; SwiftUI turns it on for a filled shape, which shades the pixel
    /// columns the edges fall in differently).
    ///
    /// Only under Bold Text is it left out: SwiftUI applies the legibility weight on top of
    /// the font's, so the advance measured here would be another font's. The width is used
    /// only while it is the width of the text now in the field.
    ///
    /// The rule is the text layout's, not a setting's, so it is applied on every major, content
    /// size, appearance and style, editing or not. It was drawn and measured on 17.5 (iPhone 15,
    /// light, L) and run in the matrix of 2026-11-22 (section 12 of the parity host's
    /// MEASUREMENTS.md); on 27.0, where the text is Medium ("map" 34.1037 pt), the reference's
    /// token at 81.10 against the clone's 82.00 is this 0.23 pt and two whole pixels.
    private func tokenSubpixelShift(_ metrics: ZTronSearchFieldMetrics) -> CGFloat {
        Self.tokenSubpixelShift(
            interface: layoutDirection, rowDirection: rowDirection, hasTokens: !tokens.isEmpty, text: text,
            placed: placedText, boldText: legibilityWeight == .bold, scale: displayScale
        ) { ZTronTextAdvance.width(of: $0, size: metrics.fontSize, weight: metrics.fontWeight) }
    }

    static func tokenSubpixelShift(
        interface: LayoutDirection, rowDirection: LayoutDirection, hasTokens: Bool, text: String, placed: ZTronPlacedText?,
        boldText: Bool, scale: CGFloat, advance: (String) -> CGFloat?
    ) -> CGFloat {
        guard interface == .rightToLeft, rowDirection == .rightToLeft, hasTokens, !text.isEmpty, !boldText,
              let placed, placed.text == text, scale > 0, let exact = advance(text) else { return 0 }
        let excess = placed.width - exact
        // Rounding up to whole pixels leaves less than a pixel; anything else is not that.
        guard excess > 0, excess < 1 / scale else { return 0 }
        // Under a right-to-left layout a positive translation moves a view to the left.
        return excess
    }

    /// Whether a stretch of the row from `minX` to `maxX`, in the text area's coordinates,
    /// is cut by one of the area's edges: partly inside and partly beyond it. A hundredth of
    /// a point is layout's noise.
    static func isCut(from minX: CGFloat, to maxX: CGFloat, areaWidth: CGFloat) -> Bool {
        guard maxX > minX, areaWidth > 0 else { return false }
        let cutLeft = minX < -0.01 && maxX > 0
        let cutRight = maxX > areaWidth + 0.01 && minX < areaWidth
        return cutLeft || cutRight
    }

    /// Whether the text is drawn fading out toward the edge of the text area that cuts it.
    /// The reference's field does so while it is not editing: at AX5 on 17.5 (iPhone 15, a
    /// token and "harbor" in a 301.67 pt area, both layout directions) the text's opacity
    /// falls in a straight line over 49.96 pt to nothing at the area's right edge, which is
    /// the tokens' fade (`overflowFadeLength`, 50 pt); the reference's layer tree carries no
    /// mask for it, so the text's own drawing fades (section 14.6 of the parity host's
    /// MEASUREMENTS.md, cause 12). While editing the row scrolls and nothing was measured to
    /// fade: the text is the input's own. `placed` is the text as the row laid it out, which
    /// says whether an edge cuts it; a measurement of another text says nothing.
    static func fadesCutText(isEditing: Bool, text: String, placed: ZTronPlacedText?) -> Bool {
        guard !isEditing, !text.isEmpty, let placed, placed.text == text else { return false }
        return placed.isCut
    }

    /// The sampled room after the content, on the side its paragraph ends. The caret
    /// room `caretRoomAfterToken` is sampled from an editing field that scrolled an
    /// overflowing row to its end; it belongs to the field editor. A field that is not
    /// editing, or whose row stands at an edge only by alignment (after a delete-key deletion
    /// under right to left), ends the row at the last token's slot, `tokenSpacing` −
    /// `tokenLeadingInset` past the token (17.5 and 18.6: the token at the area's edge plus
    /// `tokenLeadingInset`, where the caret room put it ⅔ pt further). A paragraph that runs
    /// against the interface's direction (host-set Latin text under right to left) keeps no
    /// room: its text ends flush with the area.
    ///
    /// The sampled rooms are right for the content they were sampled with. A row that scrolls
    /// to its end takes the room its own width calls for instead (`ZTronRowWidth`, from iOS
    /// 16, where the row's layout can know it); this is what a row that does not scroll
    /// keeps, and every row before iOS 16.
    static func roomAfterContent(
        _ metrics: ZTronSearchFieldMetrics, hasText: Bool, hasTokens: Bool, scrollsToEnd: Bool, mixedParagraph: Bool
    ) -> CGFloat {
        if mixedParagraph { return 0 }
        if hasText { return metrics.caretRoomAfterText }
        guard hasTokens else { return 0 }
        return scrollsToEnd ? metrics.caretRoomAfterToken : metrics.tokenSpacing - metrics.tokenLeadingInset
    }

    /// The part of the room after the content that is the content's own: the last token's
    /// slot, `tokenSpacing` − `tokenLeadingInset` past the token, where no text follows it.
    /// The reference's content ends there (the width of its text layout: 981.33 pt for twelve
    /// tokens whose last ends at 980.00, 17.5 at L).
    static func slotAfterContent(_ metrics: ZTronSearchFieldMetrics, hasText: Bool, hasTokens: Bool, mixedParagraph: Bool) -> CGFloat {
        mixedParagraph || hasText || !hasTokens ? 0 : metrics.tokenSpacing - metrics.tokenLeadingInset
    }

    /// How much nearer its edge the clear button stands under a right-to-left layout than a
    /// mirror of the sampled place. The reference's clear image sits at the left of a slot
    /// as wide as the image rounded to the nearest whole point, 5⅓ pt from the field's
    /// trailing edge at 3x: under right to left the image is 5⅓ pt from the left edge at every
    /// content size, where the mirror of its left-to-right place is 5⅔ pt at the extra-small
    /// to large sizes and AX1 (a 19.67 pt image in a 20 pt slot at the large size), 5 pt at
    /// the extra-large size and AX5 (22.33 in 22, 49.33 in 49) and 5⅓ elsewhere. Measured on
    /// 17.5 at 3x at the twelve sizes in both directions (section 14.6 of the parity host's
    /// MEASUREMENTS.md, cause 10); none for the whole 20 pt of iOS 26 and 27.
    ///
    /// The shift is taken in whole device pixels, toward none: ⅓ pt is one pixel at 3x, where
    /// it was measured, and none at 2x, where the reference's clear symbol under right to left
    /// is the mirror of its left-to-right one (iPad (10th generation), 17.5 and 18.6, section
    /// 13.2 of the parity host's MEASUREMENTS.md: ⅓ pt drawn at 2x moved the clone's symbol a
    /// whole pixel left of the reference's).
    static func clearButtonShift(
        _ metrics: ZTronSearchFieldMetrics, layoutDirection: LayoutDirection, displayScale: CGFloat = 3
    ) -> CGFloat {
        guard layoutDirection == .rightToLeft, displayScale > 0 else { return 0 }
        let width = metrics.clearButtonWidth
        // The nearest whole point, a half down: the 43.5 pt image of AX4 at 2x is 5 pt from
        // the trailing edge where the others are 5.5, in a 43 pt slot. The sampled widths
        // carry the sampler's floating-point noise (19.666666666666686).
        let slot = (width - 0.5 - 0.001).rounded(.up)
        let pixels = (slot - width) * displayScale
        let whole = pixels < 0 ? (pixels - 0.01).rounded(.up) : (pixels + 0.01).rounded(.down)
        return whole / displayScale
    }

    /// Whether the inner input takes the width left in the text area beyond its text. A touch
    /// on that empty part then places the caret, as on the reference, where a touch on the far
    /// side of an input that holds only the sentinel puts the caret in front of the sentinel:
    /// under a left-to-right layout that side is the trailing one, where no touch of the
    /// scripts lands; under a right-to-left layout it is the empty leading part. Where the
    /// input's caret can be read and put back behind the sentinel (iOS 18 and later, see
    /// `inputSelectionMoved`) the input takes the width under either direction, and a touch on
    /// the empty part puts the caret at the start of the text, as the reference does in that
    /// layout (D67); before that, under right to left, the touch falls on the field, which
    /// gives the input focus with its caret at the end.
    static func inputTakesRemainingWidth(layoutDirection: LayoutDirection, canClampCaret: Bool) -> Bool {
        layoutDirection == .leftToRight || canClampCaret
    }

    /// The inner input's selection is readable and settable: iOS 18 and later.
    static var canClampCaret: Bool {
        if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) { return true }
        return false
    }

    /// The visible placeholder. It is a picture of the prompt, not an accessibility element:
    /// the input itself reports the prompt as its placeholder.
    private func placeholder(_ metrics: ZTronSearchFieldMetrics) -> some View {
        promptText
            .font(textFont(metrics))
            .modifier(ZTronPlaceholderInk(overGlass: drawsLightGlassVibrancy(metrics)))
            .lineLimit(1)
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityRepresentation { EmptyView() }
    }

    /// Whether the field draws the vibrancy fitted over light Liquid Glass (`ZTronGlassVibrancy`):
    /// the native style on a major whose fit was measured (`lightGlassVibrancy`, 27 only), in the
    /// appearance it was measured in: light, standard contrast, transparency on. The reference
    /// draws its placeholder, token fills and Cancel xmark there through a `vibrantColorMatrix`
    /// filter that computes each pixel from the glass beneath it, instead of painting a color
    /// over it. Elsewhere the sampled colors are drawn as before. Content size, direction,
    /// screen scale and Bold Text do not gate it: the fit models the filter over the glass, which
    /// they do not change (fitted at L, left to right; run in the matrix of 2026-11-22 at XS,
    /// XXXL, AX5 and right to left too, section 12 of the parity host's MEASUREMENTS.md). A major
    /// that was never sampled follows the nearest sampled one, 28 and later 27's record.
    private func drawsLightGlassVibrancy(_ metrics: ZTronSearchFieldMetrics) -> Bool {
        Self.drawsLightGlassVibrancy(
            metrics, isNative: isNative, colorScheme: colorScheme, contrast: colorSchemeContrast, reduceTransparency: reduceTransparency
        )
    }

    static func drawsLightGlassVibrancy(
        _ metrics: ZTronSearchFieldMetrics, isNative: Bool, colorScheme: ColorScheme, contrast: ColorSchemeContrast, reduceTransparency: Bool
    ) -> Bool {
        isNative && metrics.lightGlassVibrancy && metrics.material == .glass
            && colorScheme == .light && contrast == .standard && !reduceTransparency
    }

    /// Where the Cancel xmark stands from its circle's middle: the sampled `cancelSymbolOffset`
    /// (27: 1/3 pt left, from one frame dump on 27.0, iPhone 15, light, L, left to right; the
    /// dark references show the same pixel). Its cause is not known, so it is applied only in
    /// the geometry it was measured in, in any appearance and style: left to right, the L content
    /// size, no Bold Text (another weight, another image), at 3x (at 2x a third of a point is not
    /// a whole pixel). Elsewhere the xmark stays in the middle, as before.
    static func cancelSymbolOffset(
        _ metrics: ZTronSearchFieldMetrics, layoutDirection: LayoutDirection, contentSize: DynamicTypeSize, boldText: Bool,
        displayScale: CGFloat
    ) -> CGFloat {
        guard metrics.cancelIsSymbol, layoutDirection == .leftToRight, contentSize == .large, !boldText, displayScale == 3
        else { return 0 }
        return metrics.cancelSymbolOffset
    }

    private var promptText: Text {
        prompt ?? ZTronSearchFieldStrings.search
    }

    /// Whether the field takes the end of editing from UIKit's report as well as from SwiftUI's
    /// focus state: iOS 17, where SwiftUI drops the focus state of an input UIKit is still
    /// editing whenever the window's keyboard-focus system lets go of it (`ZTronInputFocus`); of
    /// the simulators run, only the iPad has that system. Measured on the 17.5 iPad (the drop),
    /// the 17.5 iPhone (no drop; this path gives the same events there) and the 18.6 iPad (no
    /// drop); 17.0 to 17.4 are taken to behave as 17.5 and 18.0 to 18.5 as 18.6, unmeasured. 15
    /// and 16 were not measured (no usable simulator) and keep the focus state alone, as before.
    /// `os(iOS)` covers Mac Catalyst and iPad apps on a Mac or on visionOS too.
    nonisolated static var takesEditingFromInput: Bool {
        #if os(iOS)
        if #available(iOS 18.0, *) { return false }
        if #available(iOS 17.0, *) { return true }
        #endif
        return false
    }

    private func textField(_ metrics: ZTronSearchFieldMetrics, drawsText: Bool = true) -> some View {
        Group {
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                TextField("", text: inputBinding, selection: inputSelectionBinding, prompt: promptText)
            } else if Self.takesEditingFromInput {
                editingReportingInput
            } else {
                TextField("", text: inputBinding, prompt: promptText)
            }
        }
        .textFieldStyle(.plain)
        .font(textFont(metrics))
        // Not drawn while a faded copy of the text stands in for it (`fadesCutText`).
        .foregroundColor(drawsText ? .primary : .clear)
        // A selected token is the selection: the reference shows no caret then.
        .tint(selection.isEmpty ? nil : Color.clear)
        .focused($isFocused)
        .submitLabel(configuration.returnKey.submitLabel)
        .disableAutocorrection(true)
        .zTronKeyboard(configuration.keyboard, content: configuration.textContent)
        .disabled(!isEnabled || inputResigning)
        .onSubmit(submitted)
        .zTronDeleteKey { deleteKeyPressed() }
        // A touch on the input places its caret and, as any touch outside the tokens,
        // deselects a selected token.
        .simultaneousGesture(TapGesture().onEnded(tappedInput))
        .accessibilityAddTraits(.isSearchField)
        .accessibilitySortPriority(ZTronAccessibilityOrder.input)
        .accessibilityLabel(promptText)
        .accessibilityValue(Text(verbatim: accessibilityValue))
    }

    /// The inner input on iOS 17: the initializer whose callback reports UIKit's editing
    /// (`ZTronInputFocus`). It takes no prompt. Its title is the placeholder assistive
    /// technologies read, never drawn (the input always holds the sentinel), so it is the
    /// prompt's key or string, the package's "Search" when there is no prompt, or empty for a
    /// host's `Text`, which cannot be read as a string.
    /// One view whatever the prompt, not a branch per kind: a prompt that changes mid-edit must
    /// not replace the input, which would end UIKit's editing.
    private var editingReportingInput: TextField<Text> {
        switch promptTitle {
        case .key(let key):
            TextField(key, text: inputBinding, onEditingChanged: inputEditingChanged)
        case .verbatim(let title):
            TextField(title, text: inputBinding, onEditingChanged: inputEditingChanged)
        }
    }

    /// What the inner input edits. A change the user makes is noted here and acted on as the
    /// view updates (see `body`), in the same frame: what the field makes of it (a token for
    /// the typed text, the sentinel put back) is on screen with the keystroke, as in the
    /// reference. It cannot be acted on right here: SwiftUI does not give its input a new text
    /// in the update that follows a change the input reported itself.
    private var inputBinding: Binding<String> {
        Binding(
            get: {
                inputRecord.given = buffer
                return buffer
            },
            set: { raw in
                guard raw != buffer else { return }
                // What the input held before the first change not yet acted on.
                if inputRecord.held == nil { inputRecord.held = buffer }
                buffer = raw
            }
        )
    }

    /// The shortest change that counts as an animation: six frames of the 60 Hz display the
    /// durations were sampled on. Anything shorter is drawing in steps, which nobody sees as
    /// motion and which varies by a frame or two from one run to the next.
    private static var shortestAnimation: Double { 0.1 }

    private static var sentinelScalar: Unicode.Scalar { ZTronSearchFieldCore<Schema>.sentinelScalar }

    /// How many sentinels a string of the inner input begins with.
    private static func leadingSentinels(in raw: String) -> Int {
        raw.unicodeScalars.prefix { $0 == sentinelScalar }.count
    }

    /// The inner input went from holding `held` to holding `raw`.
    private func inputChanged(from held: String, to raw: String) {
        // Behind two sentinels, a backspace at the start of the text takes one of them and
        // leaves the text as it was: the same key as the one that takes the only sentinel. The
        // core is given the input without any sentinel then, and decides what the loss was: a
        // backspace at the start, or a selection that covered the sentinel replaced by the
        // text it held (C2-m04-ui-14).
        let given = Self.leadingSentinels(in: held)
        let wasEmpty = core.text.isEmpty && core.tokens.isEmpty
        perform { $0.inputChanged(to: raw, sentinelsGiven: given, policies: policies) }
        // The typed paragraph's direction is its first strong character's: read again while the
        // text typed so far has none ("1", "#", a space).
        if metrics.typedParagraphFollowsKeyboard, hostTextDirection == nil, core.tokens.isEmpty, !core.text.isEmpty,
           wasEmpty || typedParagraphDirection == nil {
            typedParagraphDirection = ZTronBidi.paragraphDirection(of: core.text)
        }
        // A paragraph the host set follows its first strong character as the user edits it:
        // replaced with Arabic, it runs right to left.
        if hostTextDirection != nil, let direction = ZTronBidi.paragraphDirection(of: core.text) {
            hostTextDirection = direction
        }
    }

    /// What the inner input holds behind the field's own sentinels: the text, as far as the
    /// field knows. The text may hold U+200B of its own (D204); the field's come first.
    private static func textPart(of buffer: String) -> Substring {
        var scalars = buffer.unicodeScalars[...]
        while scalars.first == sentinelScalar { scalars = scalars.dropFirst() }
        return Substring(scalars)
    }

    /// The inner input's selection. The input reports its selection before it reports the
    /// change of text that moved it, so a report is only noted here and looked at once the
    /// text is in.
    @available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
    private var inputSelectionBinding: Binding<TextSelection?> {
        Binding(
            get: { inputSelection as? TextSelection },
            set: { selection in
                inputSelection = selection
                inputSelectionReports &+= 1
            }
        )
    }

    /// The inner input's selection moved. A change of the text reports the caret itself, in
    /// the reference's order; what is reported from here is a selection that moved on its own.
    private func inputSelectionMoved() {
        guard #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) else { return }
        guard Self.textPart(of: buffer) == core.text, let selection = inputSelection as? TextSelection,
              case .selection(let range) = selection.indices,
              let units = Self.utf16Offsets(of: range, in: buffer) else { return }
        let sentinels = Self.leadingSentinels(in: buffer)
        if units.lowerBound < sentinels {
            // The caret was put in front of the sentinel (the Left arrow from the start of the
            // text, Home, the keyboard's trackpad): on screen that is the start of the text,
            // where a backspace must select the last token, and in front of the sentinel it
            // would delete nothing. The caret is put back behind the sentinel, where a
            // backspace takes the sentinel (D9).
            let utf16 = buffer.utf16
            let behind = utf16.index(utf16.startIndex, offsetBy: min(sentinels, utf16.count))
            let end = utf16.index(utf16.startIndex, offsetBy: min(max(units.upperBound, sentinels), utf16.count))
            inputSelection = behind == end ? TextSelection(insertionPoint: behind) : TextSelection(range: behind..<end)
        }
        let text = max(units.lowerBound - sentinels, 0)..<max(units.upperBound - sentinels, 0)
        guard text != core.textSelection else { return }
        perform { $0.textSelectionChanged(to: text, policies: policies) }
    }

    /// Whether the inner input's caret stands at the start of the text (behind the sentinel,
    /// or in front of it), as far as its last report says; `nil` where the input reports no
    /// selection (before iOS 18) or has not reported one.
    private var inputCaretIsAtTextStart: Bool? {
        guard #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) else { return nil }
        guard let selection = inputSelection as? TextSelection, case .selection(let range) = selection.indices,
              let units = Self.utf16Offsets(of: range, in: buffer) else { return nil }
        return units.isEmpty && units.lowerBound <= Self.leadingSentinels(in: buffer)
    }

    /// The UTF-16 offsets of a range the inner input reported, in `string`: what the input
    /// holds, as far as the field knows.
    ///
    /// The range's indices belong to the input's own copy of its text, and count in that copy's
    /// encoding: UTF-16 where the copy came from the platform's text system, UTF-8 where it is
    /// a native string. The standard library reconciles the encoding when an index is used on
    /// a string of the same content, but an index past the end of the string in its own
    /// encoding stops the program, and which encoding that is cannot be read. So the index is
    /// first checked against an ASCII string with as many characters as `string` has UTF-8
    /// bytes (the same offset in either encoding, and the furthest a valid index can be), then
    /// measured on a copy of `string` padded with ASCII to that many UTF-16 units, where it is
    /// within bounds whichever encoding it counts in, and the UTF-16 offset that comes out is
    /// held against `string`'s own length. A caret at the end of a native copy is no longer
    /// dropped, and a stale index still is (C2-m04-ui-13).
    static func utf16Offsets(of range: Range<String.Index>, in string: String) -> Range<Int>? {
        let bytes = string.utf8.count
        let limit = String(repeating: " ", count: bytes).endIndex
        guard range.upperBound <= limit, range.lowerBound <= range.upperBound else { return nil }
        let padded = string + String(repeating: " ", count: bytes - string.utf16.count)
        let units = padded.utf16
        let lower = units.distance(from: units.startIndex, to: range.lowerBound)
        let upper = units.distance(from: units.startIndex, to: range.upperBound)
        guard upper <= string.utf16.count, lower <= upper else { return nil }
        return lower..<upper
    }

    /// Puts the core's text in the inner input, behind the sentinel, unless the input holds
    /// just that already.
    ///
    /// SwiftUI gives its input a new text when the text the input is bound to is not the one
    /// it was bound to before, and otherwise leaves the input alone. That is not enough here:
    /// when a backspace takes the sentinel and the field puts it back, the bound text is what
    /// it was, and the input would be left without a sentinel. So when the text to give is the
    /// text last given, it is given behind two sentinels instead of one, which is a different
    /// string and looks the same; every sentinel is stripped from what the input reports.
    ///
    /// Where the input's selection is a binding too (iOS 18 and later) the selection is set
    /// with the text, to where the core has the caret, so that the selection the input is
    /// given is always one of the text it is given.
    private func setBuffer(from next: ZTronSearchFieldCore<Schema>) {
        if Self.leadingSentinels(in: buffer) > 0, Self.textPart(of: buffer) == next.text { return }
        var given = next.buffer
        if given == inputRecord.given { given = ZTronSearchFieldCore<Schema>.sentinel + given }
        buffer = given
        guard #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) else { return }
        guard next.isEditing else {
            inputSelection = nil
            return
        }
        let units = given.utf16
        let sentinels = Self.leadingSentinels(in: given)
        let lower = units.index(units.startIndex, offsetBy: min(sentinels + next.textSelection.lowerBound, units.count))
        let upper = units.index(units.startIndex, offsetBy: min(sentinels + next.textSelection.upperBound, units.count))
        inputSelection = lower == upper ? TextSelection(insertionPoint: lower) : TextSelection(range: lower..<upper)
    }

    /// What the reference tells assistive technologies the field holds: the labels of the
    /// tokens, then the field's content, in which every token is an object replacement
    /// character, then the text. Copied from the reference's accessibility tree.
    private var accessibilityValue: String {
        guard !tokens.isEmpty else { return text }
        return tokens.map(\.text).joined(separator: ", ") + ", "
            + String(repeating: "\u{FFFC}", count: tokens.count) + text
    }

    /// When the host supplies an editing policy, a tap on the input's place lands on this gate
    /// first, which asks the policy and only then focuses the input, so a denial shows no
    /// focus flicker. Focus that arrives another way (the host's `.focused` binding) is put to
    /// the policy by the core as it arrives, as `becomeFirstResponder` asks
    /// `textFieldShouldBeginEditing`; the input itself is never disabled for it (C1-s04-ui-10).
    /// The tap goes by where it landed, like every other (`touched`).
    @ViewBuilder private var editingGate: some View {
        if configuration.editingPolicy != nil && !core.isEditing {
            Color.clear
                .contentShape(Rectangle())
                .modifier(ZTronLocatedTap(space: .named(fieldSpace)) { touched(at: $0, otherwise: .field) })
        }
    }

    /// Whether the inner input takes touches of its own. Not at rest behind tokens with no
    /// text: all there is of it then is the caret's room, 1.33 to 2.33 pt wide, which lies in
    /// the last token's slot, and a touch there is that slot's. The platform's text field
    /// takes a touch on its frame whatever SwiftUI draws over it, the slot's touch view and the
    /// gate above included, and began editing where the reference does nothing (17.5 at L
    /// right to left, `token-overflow` at rest: a touch 0.33 pt inside the slot's far edge;
    /// section 14.6 of the parity host's MEASUREMENTS.md, cause 16). A field with text keeps
    /// the input's own touch, which is what places the caret.
    ///
    /// Out of hit testing the input stands where it stood (the same frame on the screen at
    /// rest and editing), but Auto Layout no longer sees it there: an anchor of the text field
    /// read from outside the hosting view was 7 pt off at L, the input's distance from the
    /// field's top.
    private var inputTakesTouches: Bool {
        core.isEditing || !text.isEmpty || tokens.isEmpty
    }

    /// A token as it is drawn: icon, label and rounded background.
    /// `subpixelShift` (less than a pixel, in the view's own direction) and `subpixelRise`
    /// (at most half a pixel, downward) move the label and the fill off the pixel grid, and
    /// the icon where the major resamples it with the label (`tokenIconResampledWithLabel`;
    /// see `tokenSubpixelShift` and `tokenLabelTop`): UIKit puts the token's
    /// view at a place that is not on the grid, and its layers are resampled there. The fill
    /// is then drawn without antialiasing and resampled with the move, which is what gives
    /// the reference's edge (17.5 at 2x: 0 pixels of the token over ΔE 2, the largest 0.63;
    /// an antialiased fill moved the same way, 1.75). A selected token is drawn at the same
    /// place, but for its fill under a range selection (`underRangeSelection`, `tokenFillRise`).
    private func tokenShape(
        _ token: ZTronSearchToken<Schema>, _ metrics: ZTronSearchFieldMetrics, areaWidth: CGFloat, isSelected: Bool,
        underRangeSelection: Bool = false, subpixelShift: CGFloat = 0, subpixelRise: CGFloat = 0
    ) -> some View {
        let place = tokenPlace(metrics)
        let fillRise = Self.tokenFillRise(underRangeSelection: isSelected && underRangeSelection, subpixelRise: subpixelRise)
        let vibrant = drawsLightGlassVibrancy(metrics)
        let fill = isSelected
            ? (vibrant ? ZTronGlassVibrancy.selectedTokenFill : ZTronSearchColor.tokenSelectedFill.color)
            : (configuration.tokenBackground ?? (vibrant ? ZTronGlassVibrancy.tokenFill : ZTronSearchColor.tokenFill.color))
        return HStack(alignment: .firstTextBaseline, spacing: metrics.tokenIconSpacing) {
            if let systemImage = token.systemImage {
                // The icon stays on its pixel on 17 and is resampled with the label on 18.
                tokenIcon(systemImage, metrics)
                    .transformEffect(
                        metrics.tokenIconResampledWithLabel ? CGAffineTransform(translationX: subpixelShift, y: subpixelRise) : .identity
                    )
            }
            Text(token.text)
                .font(tokenFont(metrics))
                .lineLimit(1)
                .truncationMode(.tail)
                .allowsTightening(Self.tokenLabelTightens)
                .transformEffect(CGAffineTransform(translationX: subpixelShift, y: subpixelRise))
        }
        // A token that grew for a taller line keeps its label on that line's baseline, which
        // sits by the line's ascender, not in the middle of the growth. Where the line is known
        // exactly the label stands from the token's top, on whole pixels: centred, a label an
        // odd number of pixels shorter than its room starts on a half pixel, which drew the
        // label a pixel low at AX5 at 3x under Arabic (190 px in 207).
        .offset(y: place.labelLineTop ?? place.labelOffset)
        .foregroundColor((isSelected ? ZTronSearchColor.tokenSelectedText : ZTronSearchColor.tokenText).color)
        .padding(.horizontal, metrics.tokenHorizontalPadding)
        .frame(height: place.height, alignment: place.labelLineTop == nil ? .center : .top)
        // A label cut at the width limit starts where an uncut one does: the reference's label
        // then fills the token up to its trailing padding and draws what fits from its own
        // start (L: a 157 pt token holds a 149 pt label). A cut `Text` is as wide as what it
        // still shows, narrower than the room, and would stand in the middle of it.
        .frame(maxWidth: max(0, metrics.tokenWidthLimitShare * areaWidth + metrics.tokenWidthLimitExtra), alignment: Self.tokenContentAlignment)
        .background(
            RoundedRectangle(cornerRadius: metrics.tokenCornerRadius, style: .continuous)
                .fill(fill, style: FillStyle(antialiased: subpixelShift == 0 && fillRise == 0))
                .transformEffect(CGAffineTransform(translationX: subpixelShift, y: fillRise))
        )
        .fixedSize(horizontal: true, vertical: false)
    }

    /// Where a token's icon and label stand in a token wider than they are, which is a token
    /// whose label is cut at the width limit: at its leading edge, not in its middle (AX5 on
    /// 17.5, iPad (10th generation) and iPhone 15: "M…" 9 pt from the token's leading edge
    /// and 23 pt from its trailing one in the reference, 17 and 15 when centered).
    static var tokenContentAlignment: Alignment { .leading }

    /// Whether a token's label draws its letters closer together before it is cut, and keeps
    /// them so once it is: UIKit's tightening for truncation, which the reference's label has.
    /// At AX5 on the 17.5 iPad the ellipsis of "M…" stood 2 px left of the clone's, the one
    /// kept letter 1 pt narrower. TextKit sets a cut line's kept letters tighter than the line
    /// Core Text cuts, by 0.71 pt a letter at 53 pt (0.19 at 14 pt, 0.23 at 17, 0.42 at 23;
    /// measured on the Mac): the ellipsis at 42.87 pt against 43.58, which are the pixels
    /// 42.5 and 43.5 at 2x (section 14.6 of the parity host's MEASUREMENTS.md). A label that
    /// fits is not touched.
    static var tokenLabelTightens: Bool { true }

    /// How far below its pixel a token's fill is drawn. Under a range selection the reference
    /// covers the selected tokens with a highlight of its own, laid out on whole pixels: at 2x
    /// at the large size, where the top pixel row of a token is covered by 63 %, the row is
    /// covered whole (17.5 and 18.6), with the label and the icon where they were. The field
    /// draws no highlight; its selected fill stands in for it, on the pixel. A token selected
    /// without a range selection keeps the rise (`ZTronSearchFieldCore.showsRangeSelection`).
    static func tokenFillRise(underRangeSelection: Bool, subpixelRise: CGFloat) -> CGFloat {
        underRangeSelection ? 0 : subpixelRise
    }

    /// A token's icon: the symbol at the small scale, at the label's point size. That is what
    /// the reference shows, pixel for pixel, although the image it holds is the regular one.
    ///
    /// It is drawn as text. An `Image` of a one-layer symbol in a plain color is drawn as a
    /// vector shape, whose edges are antialiased a shade differently from the rasterized
    /// symbol the reference shows; inside `Text` the symbol is rasterized the same way.
    ///
    /// Its box is as wide as the symbol's advance, which is the width of the reference's
    /// image; the text alone is a pixel wider at some sizes (`ZTronSymbolAdvance`: "map" at
    /// the extra-small and extra-large sizes at 3x). The symbol keeps its place at the box's
    /// leading edge. Before iOS 16 the box is the text's.
    @ViewBuilder
    private func tokenIcon(_ name: String, _ metrics: ZTronSearchFieldMetrics) -> some View {
        let symbol = Text(Image(systemName: name))
        if #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *), displayScale > 0 {
            ZTronSymbolAdvanceLayout(copies: ZTronSymbolAdvance.copies, scale: displayScale) {
                symbol
                    .font(tokenFont(metrics))
                    .imageScale(.small)
                // Measured at its own width, placed in no room at all (the layout proposes
                // nothing to it): eight copies would reach far past the token otherwise.
                ZTronSymbolAdvance.run(of: symbol)
                    .font(tokenFont(metrics))
                    .imageScale(.small)
                    .lineLimit(1)
                    .hidden()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        } else {
            symbol
                .font(tokenFont(metrics))
                .imageScale(.small)
        }
    }

    /// A token on screen: drawn, faded where an edge of the text area cuts it, tappable, and
    /// one accessibility element with the token's label, as in the reference's tree.
    private func tokenChip(
        _ token: ZTronSearchToken<Schema>, _ metrics: ZTronSearchFieldMetrics, areaWidth: CGFloat,
        slot: (left: CGFloat, right: CGFloat), subpixelShift: CGFloat = 0, subpixelRise: CGFloat = 0
    ) -> some View {
        let isSelected = selection.contains(token.id)
        return tokenShape(
            token, metrics, areaWidth: areaWidth, isSelected: isSelected,
            underRangeSelection: isSelected && core.showsRangeSelection(policies: policies),
            subpixelShift: subpixelShift, subpixelRise: subpixelRise
        )
            .zTronPart(.token(token.id))
            .mask(edgeFade(metrics, areaWidth: areaWidth))
            .accessibilityRepresentation { EmptyView() }
            // The drawing stays in hit testing. A label the area's edge cuts reaches on under
            // the clear button, and a touch on it there goes to the field, which sends it
            // where it landed (`touched`). Out of hit testing (`allowsHitTesting(false)` here)
            // the fade of a cut token came out with another grain: 17.5 at XXXL at 3x,
            // `token-overflow` left to right, 2.49 % of the pixels one to three levels off.
            .overlay(
                tokenTouchArea(token, metrics, areaWidth: areaWidth, slot: slot)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(token.text))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            )
    }

    /// Where a touch on a token lands: in its slot, the token and the margins the reference
    /// gives it, which meet the neighbouring slots without overlapping.
    ///
    /// Before iOS 26 a touch on the half of the slot toward the row's start selects the token,
    /// and a touch on the other half does nothing at all: it neither selects nor begins
    /// editing. The halves follow the row's paragraph, not the interface: a host-set Latin row
    /// under a right-to-left interface selects from its left half. Measured on 17.5 (iPhone 15,
    /// L and AX5, sixteen touches across a token and its margins, at rest and editing; section
    /// 14.6 of the parity host's MEASUREMENTS.md, cause 14): at AX5 a touch 1.20 pt left of a
    /// token selects it and one 2.50 pt left does not, and a touch up to 2.00 pt past a token
    /// that text follows does nothing where one 3.50 pt past it places the caret.
    ///
    /// From iOS 26 a touch anywhere in the slot selects the token, and the slot is the same
    /// (27.0, iPhone 15 at L, the reference's layout view around its token: 1.67 pt left and
    /// 1.33 pt right of it in either direction, 2.67 pt right of one that text follows, and
    /// 3.00 pt left and 1.33 pt right in a host-set Latin row under a right-to-left interface,
    /// where a touch 0.33 pt inside the text area, 2.67 pt left of the token, selects it).
    ///
    /// The margins lie outside the token's own frame, which stays the frame of its
    /// accessibility element before iOS 26.
    ///
    /// Only the part of the slot inside the text area takes touches (`shownTouchArea`): the
    /// reference's editor clips its tokens, and what a row scrolls out of the area lies under
    /// the field's padding and the clear button's region.
    @ViewBuilder private func tokenTouchArea(
        _ token: ZTronSearchToken<Schema>, _ metrics: ZTronSearchFieldMetrics, areaWidth: CGFloat,
        slot: (left: CGFloat, right: CGFloat)
    ) -> some View {
        if metrics.tokenTouchSelectsAnywhere {
            // The shape is the clear view's, which the negative padding makes wider than the token.
            shownTouchArea(areaWidth: areaWidth, otherwise: .token(token.id))
                .background(slotReport(token.id))
                .padding(.leading, -slot.left)
                .padding(.trailing, -slot.right)
                .environment(\.layoutDirection, .leftToRight)
        } else {
            Color.clear.overlay(
                HStack(spacing: 0) {
                    shownTouchArea(areaWidth: areaWidth, otherwise: .token(token.id))
                    shownTouchArea(areaWidth: areaWidth, otherwise: .nothing)
                }
                .background(slotReport(token.id))
                // The halves in the row's order, the margins on the sides they were measured on.
                .environment(\.layoutDirection, rowDirection)
                .padding(.leading, -slot.left)
                .padding(.trailing, -slot.right)
                .environment(\.layoutDirection, .leftToRight)
            )
        }
    }

    /// A touch target that takes touches only where it lies inside the text area, which is
    /// `areaWidth` wide: SwiftUI clips what a view draws and not where it is touched. What a
    /// touch on it does goes by where the touch landed (`touched`); `target` is what it does
    /// where the OS does not say where (before iOS 16).
    private func shownTouchArea(areaWidth: CGFloat, otherwise target: ZTronTouchTarget) -> some View {
        GeometryReader { area in
            let shown = Self.shownPart(of: area.frame(in: .named(textArea)), areaWidth: areaWidth)
            Color.clear
                .contentShape(ZTronRectangles(rectangles: shown.map { [$0] } ?? []))
                .modifier(ZTronLocatedTap(space: .named(fieldSpace)) { touched(at: $0, otherwise: target) })
                .allowsHitTesting(shown != nil)
        }
    }

    /// Reports where a token's slot is, in the field's coordinates.
    private func slotReport(_ id: UUID) -> some View {
        GeometryReader { slot in
            Color.clear.preference(key: ZTronTokenSlotsKey.self, value: [id: slot.frame(in: .named(fieldSpace))])
        }
    }

    /// The part of a view that lies inside the text area, in the view's own coordinates;
    /// `frame` is the view's in the area's. `nil` where none of it does.
    static func shownPart(of frame: CGRect, areaWidth: CGFloat) -> CGRect? {
        let left = max(0, -frame.minX)
        let right = min(frame.width, areaWidth - frame.minX)
        guard right > left else { return nil }
        return CGRect(x: left, y: 0, width: right - left, height: frame.height)
    }

    /// The margins of a token's slot, on its left and on its right: what the row's layout
    /// leaves around the token, shared with its neighbours as the reference shares it.
    /// Between two tokens `tokenLeadingInset` belongs to the token on the right and the rest of
    /// `tokenSpacing` to the token on the left, in either direction. The first token's slot
    /// starts where the row does, and the last one's ends where the text starts, or where the
    /// content ends (`slotAfterContent`): at L on 17.5, 1.67 pt left and 1.33 pt right of a
    /// token, 2.67 pt right of one that text follows, and 3.00 pt left and 1.33 pt right of a
    /// token in a host-set Latin row under a right-to-left interface.
    static func tokenSlotInsets(
        _ metrics: ZTronSearchFieldMetrics, index: Int, count: Int, hasText: Bool, rowDirection: LayoutDirection,
        interfaceDirection: LayoutDirection
    ) -> (left: CGFloat, right: CGFloat) {
        let shift = tokenShift(metrics, rowDirection: rowDirection, interfaceDirection: interfaceDirection, hasTokens: true)
        let left = metrics.tokenLeadingInset
        let right = metrics.tokenSpacing - metrics.tokenLeadingInset
        // Before the first token and after the last, as `row` and `input` lay them out.
        let start = max(0, metrics.tokenLeadingInset - shift)
        let end = max(0, (hasText ? metrics.tokenTextSpacing : right) + shift)
        let isFirst = index == 0
        let isLast = index == count - 1
        if rowDirection == .leftToRight {
            return (isFirst ? start : left, isLast ? end : right)
        }
        return (isLast ? end : left, isFirst ? start : right)
    }

    /// The opacity of a token across its width: full, except toward an edge of the text area
    /// that cuts it, where it falls to nothing at the edge.
    private func edgeFade(_ metrics: ZTronSearchFieldMetrics, areaWidth: CGFloat) -> some View {
        GeometryReader { token in
            let frame = token.frame(in: .named(textArea))
            let length = metrics.overflowFadeLength
            if frame.width > 0, frame.minX < 0, frame.maxX > 0 {
                // Cut by the left edge: clear up to the edge, opaque one fade length past it.
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: -frame.minX / frame.width),
                        .init(color: .black, location: (length - frame.minX) / frame.width),
                    ],
                    startPoint: .leading, endPoint: .trailing
                )
                .environment(\.layoutDirection, .leftToRight)
            } else if frame.width > 0, frame.minX < areaWidth, frame.maxX > areaWidth {
                LinearGradient(
                    stops: [
                        .init(color: .black, location: (areaWidth - length - frame.minX) / frame.width),
                        .init(color: .clear, location: (areaWidth - frame.minX) / frame.width),
                    ],
                    startPoint: .leading, endPoint: .trailing
                )
                .environment(\.layoutDirection, .leftToRight)
            } else {
                Color.black
            }
        }
    }

    // MARK: Behavior

    private var behavior: ZTronSearchFieldBehavior {
        ZTronSearchFieldBehavior.behavior(forMajorVersion: ZTronSearchFieldMetrics.runningMajorVersion) ?? .newestSampled
    }

    private var policies: ZTronSearchFieldCore<Schema>.Policies {
        let schema = ObjectIdentifier(Schema.self)
        var policies = ZTronSearchFieldCore<Schema>.Policies()
        policies.deletion = configuration.tokenDeletion
        policies.textInputPolicy = configuration.textInputPolicy
        policies.editingPolicy = configuration.editingPolicy
        policies.onClear = configuration.onClear
        if let rule = configuration.textToToken[schema] {
            policies.textToToken = { rule($0) as? ZTronSearchToken<Schema> }
        }
        if let veto = configuration.onTokenDelete[schema] {
            policies.onTokenDelete = { veto($0) }
        }
        policies.behavior = behavior
        if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
            policies.reportsTextSelection = true
        }
        return policies
    }

    /// Runs one input through the core and applies what it did to the bindings.
    private func perform(_ action: (inout ZTronSearchFieldCore<Schema>) -> ZTronSearchFieldCore<Schema>.Outcome) {
        var next = core
        next.adopt(text: text, tokens: tokens, selection: selection)
        let outcome = action(&next)
        apply(next, outcome)
    }

    private func apply(_ next: ZTronSearchFieldCore<Schema>, _ outcome: ZTronSearchFieldCore<Schema>.Outcome) {
        let deletedByUser = outcome.events.contains { if case .tokensChanged = $0 { return true } else { return false } }
            && next.tokens.count < core.tokens.count && !outcome.cancelled
        if deletedByUser, layoutDirection == .rightToLeft, !next.tokens.isEmpty || !next.text.isEmpty {
            deletionMovedContentLeft = true
        }
        let update = {
            core = next
            if tokens != next.tokens { tokens = next.tokens }
            if text != next.text { text = next.text }
        }
        let duration = metrics.tokenInsertionDuration
        if outcome.insertedToken, duration >= Self.shortestAnimation {
            // The typed text becomes a token with the system's insertion animation, where the
            // reference animates it. A reference that is done within a few frames animates
            // nothing: it draws the token in steps (its background, its label, its selection),
            // where SwiftUI draws it at once.
            withAnimation(.easeOut(duration: duration), update)
        } else {
            update()
        }
        setBuffer(from: next)
        if selection != next.selection {
            if let externalSelection { externalSelection.wrappedValue = next.selection } else { ownSelection = next.selection }
        }
        for event in outcome.events {
            for observer in configuration.onEvent { observer(event) }
        }
        if !outcome.reportedSelections.isEmpty {
            for selection in outcome.reportedSelections {
                for observer in configuration.onSelectionChanged { observer(selection) }
            }
        } else if outcome.selectionChanged {
            let selection = next.hostSelection(policies: policies)
            for observer in configuration.onSelectionChanged { observer(selection) }
        }
        if outcome.resignsFocus { resignFocus() }
        if outcome.takesFocus { requestFocus() }
        if outcome.cancelled {
            for action in configuration.onSearchCancel { action() }
        }
    }

    /// The bindings changed from outside the field. A conversion the host made through them
    /// (a token appended, the text cleared) is applied as `textToToken` applies its own: the
    /// token selected where the reference selects it, the selection reported.
    private func synchronize() {
        if text != core.text {
            // The host set the text: a new paragraph, in its natural direction.
            hostTextDirection = text.isEmpty ? nil : ZTronBidi.paragraphDirection(of: text)
        } else if text.isEmpty {
            hostTextDirection = nil
        }
        if text != core.text || tokens != core.tokens || !hasContent {
            deletionMovedContentLeft = false
        }
        if text != core.text || tokens != core.tokens || text.isEmpty {
            // The host set the content, or the typed paragraph is gone.
            typedParagraphDirection = nil
        }
        var next = core
        let outcome = next.adopt(text: text, tokens: tokens, selection: selection, policies: policies, reportsTokenMoves: true)
        apply(next, outcome)
    }

    /// The delete key of a hardware keyboard (iOS 17 and later). Taken here, so that the input
    /// never acts on it, when it means a token: a selected token goes; at the start of the
    /// text, where there is no text or where the input's caret was last reported there (iOS
    /// 18 and later), the last token is selected or deleted, wherever the caret stood in front
    /// of or behind the sentinel (D9). Anywhere else the input deletes its character.
    private func deleteKeyPressed() -> Bool {
        if !selection.isEmpty {
            perform { $0.deleteSelection(policies: policies) }
            return true
        }
        guard core.text.isEmpty || inputCaretIsAtTextStart == true else { return false }
        perform { $0.deleteBackwardAtStart(policies: policies) }
        return true
    }

    private func submitted() {
        // SwiftUI's input gives up focus on the search key; the reference keeps it where the
        // parity host recorded that it does, so focus is put back without a word in the log.
        restoresFocus = behavior.submitKeepsEditing && core.isEditing
        perform { $0.submit(policies: policies) }
    }

    private func tappedToken(_ id: UUID) {
        guard !core.isEditing else {
            perform { $0.tapToken(id, policies: policies) }
            return
        }
        // The reference begins editing first and selects the token then.
        tappedWhileIdle = id
        requestFocus()
        if !beginRequested { tappedWhileIdle = nil }
    }

    /// The field as laid out: its size, the text area in its coordinates, and its origin in
    /// global coordinates; from the text area's frame and the padding around it.
    private func fieldLayout(_ metrics: ZTronSearchFieldMetrics) -> (size: CGSize, area: CGRect, origin: CGPoint)? {
        guard let area = rowGeometry?.area else { return nil }
        let padding = textAreaPadding(metrics)
        let rightToLeft = layoutDirection == .rightToLeft
        let left = rightToLeft ? padding.trailing : padding.leading
        let right = rightToLeft ? padding.leading : padding.trailing
        return (
            CGSize(width: area.width + left + right, height: area.height),
            CGRect(x: left, y: 0, width: area.width, height: area.height),
            CGPoint(x: area.minX - left, y: area.minY)
        )
    }

    /// A touch that one of the field's targets was handed. What it does goes by where it
    /// landed, in the field's coordinates, and not by the target that got it: SwiftUI hands a
    /// touch that is on no target to one a few points away, the nearest in front first. A
    /// touch 1.33 to 5.33 pt past the shown end of a token the area's edge cuts went to that
    /// token's slot, although it lay on the clear button's region behind it; a touch 1.67 to
    /// 7.67 pt under the field went to the field's targets (17.5, the clear maps of section
    /// 14.6 of the parity host's MEASUREMENTS.md, cause 15). `target` is what the touch does
    /// where the OS does not say where it landed (before iOS 16), or before the first layout.
    private func touched(at location: CGPoint?, otherwise target: ZTronTouchTarget) {
        let metrics = metrics
        let layout = fieldLayout(metrics)
        var target = target
        if let location, let layout {
            target = Self.touchTarget(
                at: location, field: layout.size, area: layout.area, slots: tokenSlots.frames,
                selectsAnywhere: metrics.tokenTouchSelectsAnywhere, rowDirection: rowDirection, isEditing: core.isEditing,
                clearRegion: showsClearButton ? clearTouchRegion(metrics, fieldSize: layout.size) : nil
            )
        }
        switch target {
        case .beside:
            // The reference's bar begins editing on a touch in the margin it keeps around its
            // field (10 pt above and below, 8 pt beside, at rest; while editing the same touch
            // does nothing). The field has no margin of its own: this is such a touch only
            // where no other view took it.
            requestFocus()
        case .token(let id):
            tappedToken(id)
        case .nothing:
            break
        case .clear:
            perform { $0.clear(policies: policies) }
        case .field:
            let global = location.flatMap { place in layout.map { CGPoint(x: place.x + $0.origin.x, y: place.y + $0.origin.y) } }
            tappedOutsideTokens(at: global)
        }
    }

    /// What a touch at `point` does; everything in the field's coordinates.
    ///
    /// In the order the reference's views stand in (UIKit's hit test on 17.5, 18.6 and 27.0;
    /// section 14.6 of the parity host's MEASUREMENTS.md, causes 14 and 15): a token's slot,
    /// as far as the text area shows it; the clear button's region; the field.
    ///
    /// Before iOS 26 the half of a slot toward the row's start selects the token and the
    /// other half does nothing. At rest the halves are those of the part that is shown: of
    /// "Calculators", a token of 119 pt that the area's right edge cuts after 53 pt, a touch
    /// 22.33 pt in selects and one 28.33 pt in does nothing, as every touch from there to the
    /// edge. While the field is editing they are the halves of the whole token, and the field
    /// itself answers for the part the area's edge hides: of "Outbreak", 96 pt of which the
    /// row has scrolled 50.67 pt out past the area's left edge, every touch on the first
    /// 45.33 pt selects, all of them in the field's padding, 2 to 26 pt from its edge, and
    /// none from 48.33 pt on does anything (17.5, iPhone 15 at L, `token-overflow`; the
    /// editor lays the row out as far as it goes, and at rest the line ends with the area).
    static func touchTarget(
        at point: CGPoint, field: CGSize, area: CGRect, slots: [UUID: CGRect], selectsAnywhere: Bool,
        rowDirection: LayoutDirection, isEditing: Bool, clearRegion: ZTronClearTouchRegion?
    ) -> ZTronTouchTarget {
        guard CGRect(origin: .zero, size: field).contains(point) else { return .beside }
        func half(of id: UUID, splitAt middle: CGFloat) -> ZTronTouchTarget {
            if selectsAnywhere { return .token(id) }
            return (point.x < middle) == (rowDirection == .leftToRight) ? .token(id) : .nothing
        }
        for (id, slot) in slots {
            let shown = slot.intersection(area)
            guard !shown.isNull, !shown.isEmpty, shown.contains(point) else { continue }
            return half(of: id, splitAt: isEditing ? slot.midX : shown.midX)
        }
        if let clearRegion {
            if clearRegion.swallows(at: point) { return .nothing }
            if clearRegion.clears(at: point) { return .clear }
        }
        // What the area hides of a token, under the field's padding. Not measured from iOS 26.
        if isEditing, !selectsAnywhere {
            for (id, slot) in slots where slot.contains(point) { return half(of: id, splitAt: slot.midX) }
        }
        return .field
    }

    private func tappedOutsideTokens(at location: CGPoint?) {
        tappedInput()
        if !rowStartsAtContentEdge(metrics), Self.canClampCaret, let location, let rowGeometry,
           rowGeometry.holdsEmptyPart(at: location) {
            // The touch is on the empty part, before the start of the row's paragraph.
            caretToTextStart = true
            if core.isEditing { putCaretAtTextStart() }
        }
        requestFocus()
        // A begin the policy denied (or one already asked for) leaves no caret to place.
        if !core.isEditing, !beginRequested { caretToTextStart = false }
    }

    /// Puts the input's caret at the start of the text, behind the sentinel, and reports it.
    private func putCaretAtTextStart() {
        caretToTextStart = false
        guard #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) else { return }
        let units = buffer.utf16
        let behind = units.index(units.startIndex, offsetBy: min(Self.leadingSentinels(in: buffer), units.count))
        inputSelection = TextSelection(insertionPoint: behind)
        inputSelectionMoved()
    }

    private func tappedInput() {
        guard !selection.isEmpty else { return }
        perform { $0.deselect(policies: policies) }
        // Where the touch put the input's caret is reported once the input has settled it
        // (`onChange(of: inputSelectionReports)`), not here: the input places its caret in
        // steps (the touch point, then the end of the word under it), and the reference
        // reports one move only (C2-m04-ui-04).
    }

    private func requestFocus() {
        guard !core.isEditing, !beginRequested else { return }
        let request = core.mayBeginEditing(policies: policies)
        for observer in configuration.onEvent { observer(request.event) }
        guard request.allowed else { return }
        beginRequested = true
        isFocused = true
    }

    /// The inner input's focus state changed. On iOS 17 a loss while UIKit is still editing
    /// ends nothing until UIKit ends editing (`ZTronInputFocus`); elsewhere it is the focus
    /// change itself.
    private func focusStateChanged(to focused: Bool) {
        guard Self.takesEditingFromInput else { return focusChanged(to: focused) }
        take(inputFocus.focusStateChanged(to: focused, fieldEditing: core.isEditing))
    }

    /// UIKit began or ended editing the inner input (iOS 17).
    private func inputEditingChanged(_ editing: Bool) {
        if !editing { inputResigning = false }
        take(inputFocus.inputEditingChanged(to: editing, focusState: isFocused, fieldEditing: core.isEditing))
    }

    private func take(_ step: ZTronInputFocus.Step) {
        switch step {
        case .none:
            break
        case .report(let focused):
            focusChanged(to: focused)
        case .reportEndNextTurn:
            Task { @MainActor in
                if inputFocus.endStands(fieldEditing: core.isEditing) { focusChanged(to: false) }
            }
        case .resign:
            isFocused = false
        case .disableInput:
            inputResigning = true
            inputResignings &+= 1
            let resigning = inputResignings
            Task { @MainActor in
                // Enabled again whatever UIKit did: a field UIKit kept editing goes on editing.
                // A later disable keeps its own time.
                try? await Task.sleep(nanoseconds: Self.inputResignTimeout)
                if inputResignings == resigning { inputResigning = false }
            }
        }
    }

    /// How long the input stays disabled at most to make UIKit end editing: 0.5 s.
    static var inputResignTimeout: UInt64 { 500_000_000 }

    /// The field gives up focus (Cancel, a refused begin).
    private func resignFocus() {
        guard Self.takesEditingFromInput else {
            isFocused = false
            return
        }
        take(inputFocus.resign(focusState: isFocused))
    }

    private func focusChanged(to focused: Bool) {
        if !focused, restoresFocus {
            // The search key took focus away; it comes straight back.
            isFocused = true
            return
        }
        if focused, restoresFocus {
            restoresFocus = false
            return
        }
        var next = core
        next.adopt(text: text, tokens: tokens, selection: selection)
        // Focus that arrived on its own (the host's `.focused` binding) is put to the policy by
        // the core; a tap asked it already, through the gate.
        let requested = beginRequested
        beginRequested = false
        let result = next.focusChanged(to: focused, policies: policies, beginRequested: requested)
        apply(next, result.outcome)
        if result.keepsFocus {
            // The policy refused to end editing.
            isFocused = true
            return
        }
        if result.outcome.events.contains(.didBeginEditing) || result.outcome.events.contains(.didEndEditing) {
            for observer in configuration.onEditingChanged { observer(focused) }
        }
        if let id = tappedWhileIdle {
            tappedWhileIdle = nil
            if focused, next.isEditing { perform { $0.tapToken(id, policies: policies) } }
        }
        // The input may have placed its caret before the field knew it was editing.
        if focused, next.isEditing { inputSelectionMoved() }
        if focused, next.isEditing, caretToTextStart { putCaretAtTextStart() }
        if !focused { caretToTextStart = false }
    }
}

/// Notes about the field's inner input. A record, not state: taking a note must not
/// invalidate the view.
@MainActor
final class ZTronSearchInputRecord {
    /// The text the input was last given, noted as SwiftUI reads the binding.
    var given: String?
    /// The text the input held before the user changed it, until the change is acted on.
    var held: String?
}

/// A prompt in the form a `TextField` title takes.
enum ZTronPromptTitle {
    /// Localized in the main bundle, as `Text(_:)` localizes a key.
    case key(LocalizedStringKey)
    /// Already localized; empty for a `Text` prompt, which cannot be read as a string.
    case verbatim(String)
}

/// What the inner input holds, as a preference (see `ZTronSearchField.body`).
private struct ZTronSearchInputKey: PreferenceKey {
    static var defaultValue: String { "" }

    static func reduce(value: inout String, nextValue: () -> String) {
        value = nextValue()
    }
}

/// The laid-out width of the Cancel button's title.
/// The text area and the row of tokens and text, in global coordinates.
struct ZTronRowGeometry: Equatable {
    var area: CGRect
    var row: CGRect

    /// Whether a touch at `location` lies in the area but outside the row: the empty part.
    func holdsEmptyPart(at location: CGPoint) -> Bool {
        location.x >= area.minX && location.x <= area.maxX && (location.x < row.minX || location.x > row.maxX)
    }
}

/// The first token's laid-out left edge, in global coordinates.
private struct ZTronFirstTokenXKey: PreferenceKey {
    static var defaultValue: CGFloat? { nil }

    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = nextValue() ?? value
    }
}

private struct ZTronRowGeometryKey: PreferenceKey {
    static var defaultValue: ZTronRowGeometry? { nil }

    static func reduce(value: inout ZTronRowGeometry?, nextValue: () -> ZTronRowGeometry?) {
        value = nextValue() ?? value
    }
}

/// Where a touch is the clear button's, beyond its symbol (`ZTronSearchField.clearTouchRegion`).
struct ZTronClearTouchRegion: Equatable, Sendable {
    /// Where a touch clears the field.
    var clears: [CGRect] = []
    /// Where a touch reaches the button and ends outside it: nothing happens.
    var swallows: [CGRect] = []

    /// The parts of `rect` that lie outside `hole`, as rectangles that do not overlap: what is
    /// left and right of the hole over the whole height, then what is above and below it.
    static func parts(of rect: CGRect, outside hole: CGRect) -> [CGRect] {
        let cut = rect.intersection(hole)
        guard !cut.isNull, cut.width > 0, cut.height > 0 else { return [rect] }
        var parts: [CGRect] = []
        if cut.minX > rect.minX {
            parts.append(CGRect(x: rect.minX, y: rect.minY, width: cut.minX - rect.minX, height: rect.height))
        }
        if cut.maxX < rect.maxX {
            parts.append(CGRect(x: cut.maxX, y: rect.minY, width: rect.maxX - cut.maxX, height: rect.height))
        }
        if cut.minY > rect.minY {
            parts.append(CGRect(x: cut.minX, y: rect.minY, width: cut.width, height: cut.minY - rect.minY))
        }
        if cut.maxY < rect.maxY {
            parts.append(CGRect(x: cut.minX, y: cut.maxY, width: cut.width, height: rect.maxY - cut.maxY))
        }
        return parts
    }

    /// Whether a touch at `point` clears, by the same rule a view reads its edges with: a
    /// rectangle holds its left and top edges and not its right and bottom ones.
    func clears(at point: CGPoint) -> Bool { clears.contains { $0.contains(point) } }

    /// Whether a touch at `point` is taken and dropped.
    func swallows(at point: CGPoint) -> Bool { !clears(at: point) && swallows.contains { $0.contains(point) } }
}

/// Several rectangles as one shape: the touch target of a region that is not one rectangle.
struct ZTronRectangles: Shape {
    var rectangles: [CGRect]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for rectangle in rectangles { path.addRect(rectangle.offsetBy(dx: rect.minX, dy: rect.minY)) }
        return path
    }
}

/// A tap that knows where it landed, in `space`, where the OS can say (iOS 16).
private struct ZTronLocatedTap: ViewModifier {
    var space: CoordinateSpace = .global
    let action: (CGPoint?) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *) {
            content.gesture(SpatialTapGesture(coordinateSpace: space).onEnded { action($0.location) })
        } else {
            content.onTapGesture { action(nil) }
        }
    }
}

/// What a touch at a place in the field does (`ZTronSearchField.touchTarget`).
enum ZTronTouchTarget: Equatable, Sendable {
    /// It landed beside the field.
    case beside
    /// It selects the token.
    case token(UUID)
    /// Nothing: the half of a token's slot that selects nothing, or the strip where the clear
    /// button takes a touch and drops it.
    case nothing
    /// It clears the field.
    case clear
    /// The field's own: it begins editing, or places the caret.
    case field
}

/// Where the tokens' slots are, in the field's coordinates. A record, not state: a row that
/// scrolls must not invalidate the view.
@MainActor
final class ZTronTokenSlots {
    var frames: [UUID: CGRect] = [:]
}

/// Each token's slot, in the field's coordinates. Both copies of the row report the same.
private struct ZTronTokenSlotsKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] { [:] }

    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// A text and the width the field's layout gave it.
struct ZTronPlacedText: Equatable, Sendable {
    var text: String
    var width: CGFloat
    /// Whether an edge of the text area cuts the text where the row stands.
    var isCut = false
}

/// The text the input's hidden copy holds, as laid out. Both copies of the row report the same.
private struct ZTronPlacedTextKey: PreferenceKey {
    static var defaultValue: ZTronPlacedText? { nil }

    static func reduce(value: inout ZTronPlacedText?, nextValue: () -> ZTronPlacedText?) {
        value = nextValue() ?? value
    }
}

private struct ZTronCancelTitleWidthKey: PreferenceKey {
    static var defaultValue: CGFloat { 0 }

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// The order the reference lists its elements in: the field, the glyph, the tokens in the
/// order of the binding, the clear button. The views are declared in that order, which is the
/// order up to iOS 18; from iOS 26 the accessibility runtime orders a container's elements by
/// where they are (the glyph, left of everything under a left-to-right layout, came first, and
/// under a right-to-left one the last token did), so the order is stated.
enum ZTronAccessibilityOrder {
    static let input: Double = 3
    static let glyph: Double = 2
    /// Between the glyph and the clear button, first token highest.
    static func token(_ index: Int) -> Double { 1 + 1 / Double(index + 2) }
    static let clearButton: Double = 1
}

/// One laid-out line of a probe (see `ZTronSearchField.lineProbes`).
struct ZTronLineProbe: Equatable, Sendable {
    enum ID: Hashable, Sendable {
        /// A token label in the field's language.
        case tokenLabel
        /// The text in the field's language.
        case text
        /// The text in the language the metrics were sampled in.
        case sampledText
    }

    var height: CGFloat = 0
    /// From the top of the line to its baseline.
    var baseline: CGFloat = 0
}

/// Where a token stands in the field and how tall it is (see `ZTronSearchField.tokenPlace`).
struct ZTronTokenPlace: Equatable, Sendable {
    /// The token's top from the field's top, where UIKit has it: not always on a pixel.
    var top: CGFloat
    var height: CGFloat
    /// How far down the label and the icon stand from the middle of the token.
    var labelOffset: CGFloat
    /// The screen's scale the place is for; 0 where it is not known, and the place is the
    /// sampled one, which SwiftUI's layout puts on the grid.
    var scale: CGFloat
    /// The top of the line the label and the icon are drawn on, from the token's top, where
    /// the label's line is known exactly (`ZTronSearchField.labelLineDrop`); they are then
    /// placed from the top, not from the middle by `labelOffset`.
    var labelLineTop: CGFloat? = nil

    /// The top on the device pixel nearest to it: where the token is laid out.
    var pixelTop: CGFloat {
        scale > 0 ? (top * scale).rounded() / scale : top
    }

    /// What is left of the top beyond its pixel, at most half a pixel either way: how far down
    /// the token's label and fill are drawn from where the token is laid out. Less than a
    /// hundredth of a pixel is none.
    var fraction: CGFloat {
        let rest = top - pixelTop
        return abs(rest) * scale < 0.01 ? 0 : rest
    }
}

private struct ZTronLineProbesKey: PreferenceKey {
    static var defaultValue: [ZTronLineProbe.ID: ZTronLineProbe] { [:] }

    static func reduce(value: inout [ZTronLineProbe.ID: ZTronLineProbe], nextValue: () -> [ZTronLineProbe.ID: ZTronLineProbe]) {
        // A probe reports its height and its baseline separately: each fills its own part.
        value.merge(nextValue()) { old, new in
            ZTronLineProbe(height: max(old.height, new.height), baseline: max(old.baseline, new.baseline))
        }
    }
}

/// The field's own labels, as `Text` localized from the package's string table by the locale
/// of the SwiftUI environment the field is shown in, not by the language the process runs in,
/// which a host app that declares no Arabic never runs in (C1-s04-ui-09). `ZTronSearchStrings`
/// gives hosts the same strings as `String`.
enum ZTronSearchFieldStrings {
    /// The default prompt.
    static var search: Text { Text("Search", bundle: .module) }
    static var cancel: Text { Text("Cancel", bundle: .module) }
    /// The accessibility label of the Cancel button from iOS 26, a symbol the reference calls "Close".
    static var close: Text { Text("Close", bundle: .module) }
    /// The accessibility label of the clear button: the reference calls it "Clear text".
    static var clearText: Text { Text("Clear text", bundle: .module) }
}

/// The base direction of a paragraph, by the Unicode bidirectional algorithm's rules P2 and
/// P3: that of its first strong character. Letters of the right-to-left scripts are strong
/// right to left; other letters are strong left to right; digits, punctuation, symbols and
/// the object replacement character of a token are not strong.
enum ZTronBidi {
    static func paragraphDirection(of text: String) -> LayoutDirection? {
        for scalar in text.unicodeScalars {
            if isRightToLeft(scalar) { return .rightToLeft }
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .spacingMark:
                return .leftToRight
            default:
                continue
            }
        }
        return nil
    }

    /// Strong right-to-left: a letter of Hebrew, Arabic, Syriac, Thaana, N'Ko, Samaritan,
    /// Mandaic and their presentation forms, or of the right-to-left historic scripts, and
    /// the explicit right-to-left and Arabic letter marks.
    static func isRightToLeft(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x200F, 0x061C: return true
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF:
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
            default: return false
            }
        default:
            return false
        }
    }
}

// MARK: - Layout anchors

/// The parts of the field whose frames the parity host compares with the UIKit reference's
/// (specification section 15.7: field height, glyph, token and clear-button frames).
enum ZTronSearchFieldPart: Hashable, Sendable {
    /// The rounded background: the field itself, without the Cancel button.
    case field
    case glyph
    case token(UUID)
    case clearButton
    case cancelButton
}

/// The bounds of the field's parts, as anchors. Nothing in the product reads this key: it
/// exists so that the parity host can measure the layout without knowing how it is built.
struct ZTronSearchFieldPartsKey: PreferenceKey {
    static var defaultValue: [ZTronSearchFieldPart: Anchor<CGRect>] { [:] }

    static func reduce(value: inout [ZTronSearchFieldPart: Anchor<CGRect>], nextValue: () -> [ZTronSearchFieldPart: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private extension View {
    /// Publishes the view's bounds under a part's name, next to what its subviews published.
    func zTronPart(_ part: ZTronSearchFieldPart) -> some View {
        transformAnchorPreference(key: ZTronSearchFieldPartsKey.self, value: .bounds) { $0[part] = $1 }
    }
}

// MARK: - Platform shims

private extension View {
    /// Keyboard, content type and capitalization exist on iOS only. Autocapitalization is always
    /// off so identifiers survive typing.
    @ViewBuilder
    func zTronKeyboard(_ keyboard: ZTronKeyboard, content: ZTronTextContent) -> some View {
        #if os(iOS)
        self
            .textInputAutocapitalization(.never)
            .keyboardType({
                switch keyboard {
                case .default: return .default
                case .asciiCapable: return .asciiCapable
                case .numbersAndPunctuation: return .numbersAndPunctuation
                case .url: return .URL
                case .numberPad: return .numberPad
                case .phonePad: return .phonePad
                case .namePhonePad: return .namePhonePad
                case .emailAddress: return .emailAddress
                case .decimalPad: return .decimalPad
                case .twitter: return .twitter
                case .webSearch: return .webSearch
                case .asciiCapableNumberPad: return .asciiCapableNumberPad
                }
            }())
            .textContentType({
                switch content {
                case .none: return nil
                case .name: return .name
                case .emailAddress: return .emailAddress
                case .url: return .URL
                case .location: return .location
                case .organizationName: return .organizationName
                }
            }())
        #else
        self
        #endif
    }

    /// On iOS 17 and later a hardware keyboard reports the delete key directly.
    @ViewBuilder
    func zTronDeleteKey(_ action: @escaping () -> Bool) -> some View {
        if #available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *) {
            onKeyPress(.delete) { action() ? .handled : .ignored }
        } else {
            self
        }
    }
}

/// The colors the reference's vibrancy gives over light Liquid Glass, fitted to its pixels on
/// iOS 27.0 (iPhone 15, light, L, left to right; the filter's own values cannot be read). Over
/// the glass of an empty field (about 251, 252, 253):
/// - a token's fill is the glass times (142, 142, 147) / 255, which a normal blend of
///   (0, 0, 0.0436) at 113 / 255 gives exactly in red and green and to within a level in blue
///   (168 of 5572 px differ, ΔE 1.08, against 4283 px for the sampled color);
/// - a selected token's fill is about a quarter of the glass plus (0, 72, 191) / 255 with red at
///   0, which an opaque (0, 135, 254) gives to ΔE 1.31 (1910 px differ, none over ΔE 2, against
///   4304 px, 4297 of them over ΔE 2, ΔE 3.76 for the sampled color). A
///   two-layer blend fits closer (700 px) but the token's edge-fade mask isolates blend modes.
///
/// The selected fill is a constant: over a darker backdrop behind the bar it would drift from
/// the reference's. Used only where `drawsLightGlassVibrancy` holds.
enum ZTronGlassVibrancy {
    static let tokenFill = Color(.sRGB, red: 0, green: 0, blue: 0.0436, opacity: 113.0 / 255)
    static let selectedTokenFill = Color(.sRGB, red: 0, green: 135.0 / 255, blue: 254.0 / 255, opacity: 1)
}

/// The ink of the placeholder.
///
/// Over light Liquid Glass the reference's placeholder (secondary label, 60 % opaque) passes
/// through the glass's vibrancy, which takes 0.4 from every channel of the glass beneath it
/// (measured on iOS 27.0: glass 251, 252, 253 gives 149, 150, 151). A plus-darker blend of 60 %
/// white is that operation exactly, antialiased edges included: plus-darker gives
/// `max(0, glass + ink − 1)`. SwiftUI's own `.secondary` drawn as the content of a
/// `glassEffect` draws the same pixels; the blend keeps the placeholder where the field lays
/// it out, outside the glass. Elsewhere the sampled color is drawn as before.
struct ZTronPlaceholderInk: ViewModifier {
    var overGlass: Bool

    func body(content: Content) -> some View {
        if overGlass {
            content
                .foregroundColor(Color(white: 0.6))
                .blendMode(.plusDarker)
        } else {
            content
                .foregroundColor(ZTronSearchColor.placeholderText.color)
        }
    }
}

/// The ink of the Cancel button's xmark.
///
/// Over light Liquid Glass the reference's xmark (the label color) passes through the
/// vibrancy of its glass circle, which gives a quarter of the glass beneath it less 48 / 255
/// (measured on iOS 27.0, light, L). Over the glass the circle shows there (251) that is 15 of
/// 255, which an opaque gray draws to within one level, antialiased edges included. A two-layer
/// blend fitted to the same model differed in more pixels when measured (244 against 172), so
/// the gray is drawn. Elsewhere the glyph color is drawn as before.
struct ZTronCancelSymbolInk: ViewModifier {
    var overGlass: Bool

    func body(content: Content) -> some View {
        if overGlass {
            content
                .foregroundColor(Color(.sRGB, white: 15.0 / 255, opacity: 1))
        } else {
            content
                .foregroundColor(ZTronSearchColor.glyph.color)
        }
    }
}
