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
/// applied by default. The field never debounces and never talks to a results model.
public struct ZTronSearchField<Schema: SearchSchema>: View {
    @Binding private var text: String
    @Binding private var tokens: [ZTronSearchToken<Schema>]
    private let prompt: Text?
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
    @FocusState private var isFocused: Bool

    @Environment(\.zTronSearchField) private var configuration
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.layoutDirection) private var layoutDirection

    /// The coordinate space of the text area: where a token is, relative to the edges that cut it.
    private let textArea = "ztron.search.textArea"

    /// - Parameters:
    ///   - text: the textual portion only, never a token.
    ///   - tokens: the tokens, in order.
    ///   - prompt: localized by the host; `nil` = "Search".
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
        externalSelection = tokenSelection
    }

    private var metrics: ZTronSearchFieldMetrics {
        .metrics(
            forMajorVersion: ZTronSearchFieldMetrics.runningMajorVersion, contentSize: .init(dynamicTypeSize), legibilityWeight: legibilityWeight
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
        HStack(alignment: .top, spacing: 0) {
            field(metrics)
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
        .onChange(of: isFocused) { focusChanged(to: $0) }
        .background(tokenLabelProbe(metrics))
        .onPreferenceChange(ZTronTokenLabelHeightKey.self) { tokenLabelHeight = $0 }
    }

    /// A token label's line, laid out in the field's environment and never shown: its height is
    /// what the tokens follow (`ZTronSearchFieldMetrics.tokenHeight(forLabelHeight:)`). Under an
    /// Arabic interface the system font's line is taller than the sampled, English one, and the
    /// reference's tokens are taller with it (C1-s04-ui-09).
    private func tokenLabelProbe(_ metrics: ZTronSearchFieldMetrics) -> some View {
        Text(verbatim: "Maps")
            .font(tokenFont(metrics))
            .lineLimit(1)
            .fixedSize()
            .hidden()
            .background(GeometryReader { label in
                Color.clear.preference(key: ZTronTokenLabelHeightKey.self, value: label.size.height)
            })
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: Layout

    private var selection: Set<UUID> {
        externalSelection?.wrappedValue ?? ownSelection
    }

    private var isNative: Bool { configuration.style == .native }

    private var hasContent: Bool { !text.isEmpty || !tokens.isEmpty }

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
        Self.glyphIsVisible(showsGlyphWithContent: metrics.showsGlyphWithContent, hasContent: hasContent)
    }

    /// Whether the search glyph is drawn. At the largest content sizes UIKit hides it once the
    /// field holds tokens or text, and gives its room to the content; it keeps the glyph's
    /// view, and the glyph stays an element of its accessibility tree. So does the clone's: a
    /// glyph that is not drawn is still laid out, transparent, outside the layout metrics (D66).
    static func glyphIsVisible(showsGlyphWithContent: Bool, hasContent: Bool) -> Bool {
        showsGlyphWithContent || !hasContent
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
            .overlay(alignment: .topLeading) { content(metrics, showing: .input) }
            .overlay(alignment: .topLeading) { glyph(metrics, drawn: showsGlyph) }
            .overlay(alignment: .topLeading) { content(metrics, showing: .tokens) }
            .overlay(alignment: .topTrailing) {
                if showsClearButton { clearButton(metrics) }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: tappedOutsideTokens)
            .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func background(_ metrics: ZTronSearchFieldMetrics) -> some View {
        if isNative {
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .fill(ZTronSearchColor.searchFieldFill.color)
        } else {
            Color.clear
        }
    }

    /// The search glyph. Not drawn (`drawn == false`: the largest content sizes with content), it
    /// is still laid out and still an accessibility element, as the reference's, but no part of
    /// the layout metrics, since the reference records no frame for a glyph it hides (D66).
    private func glyph(_ metrics: ZTronSearchFieldMetrics, drawn: Bool) -> some View {
        let image = Image(systemName: "magnifyingglass")
            .font(textFont(metrics))
            .imageScale(metrics.glyphScale.imageScale)
            .foregroundColor(.secondary)
            .frame(width: metrics.glyphWidth, height: metrics.glyphHeight)
        return Group {
            if drawn {
                image.zTronPart(.glyph)
            } else {
                image.opacity(0).allowsHitTesting(false)
            }
        }
        .padding(.leading, isNative ? metrics.glyphLeading : 0)
        .padding(.top, metrics.glyphTop)
        .accessibilityIdentifier("magnifyingglass")
    }

    private func clearButton(_ metrics: ZTronSearchFieldMetrics) -> some View {
        Button {
            perform { $0.clear(policies: policies) }
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(textFont(metrics))
                .imageScale(metrics.clearButtonScale.imageScale)
                .foregroundColor(ZTronSearchColor.clearGlyph.color)
                .frame(width: metrics.clearButtonWidth, height: metrics.clearButtonHeight)
        }
        .buttonStyle(.plain)
        .zTronPart(.clearButton)
        .padding(.trailing, isNative ? metrics.clearButtonTrailing : 0)
        .padding(.top, metrics.clearButtonTop)
        .accessibilityLabel(ZTronSearchFieldStrings.clearText)
        // From iOS 18 a button made of a symbol is identified by the symbol's name; the
        // reference's clear button has no identifier.
        .accessibilityIdentifier("")
    }

    /// The Cancel button. The reference's is a system button whose title sits in a label of
    /// its own: as wide as the title rounded up to whole points, and placed where the bar
    /// puts it, which is not the middle of the button.
    private func cancelButton(_ metrics: ZTronSearchFieldMetrics) -> some View {
        Button {
            perform { $0.cancel(policies: policies) }
        } label: {
            ZTronSearchFieldStrings.cancel
                .font(.system(size: metrics.cancelFontSize, weight: metrics.fontWeight))
                .lineLimit(1)
                .fixedSize()
                .background(GeometryReader { title in
                    Color.clear.preference(key: ZTronCancelTitleWidthKey.self, value: title.size.width)
                })
                .frame(width: cancelTitleWidth > 0 ? cancelTitleWidth.rounded(.up) : nil, alignment: .leading)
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
        let leading = hasContent ? metrics.contentLeading : metrics.textLeading
        let trailing = showsClearButton ? metrics.textTrailingWithClearButton : metrics.textTrailing
        return GeometryReader { area in
            row(metrics, showing: part, areaWidth: area.size.width)
                .frame(minWidth: area.size.width, alignment: .topLeading)
                .fixedSize(horizontal: true, vertical: false)
                .frame(
                    width: area.size.width, height: area.size.height,
                    alignment: core.isEditing || layoutDirection == .rightToLeft ? .topTrailing : .topLeading
                )
                .clipped()
        }
        .coordinateSpace(name: textArea)
        .padding(.leading, isNative ? leading : leading - metrics.glyphLeading)
        .padding(.trailing, isNative ? trailing : trailing - metrics.clearButtonTrailing)
        .frame(height: metrics.fieldHeight)
    }

    private func row(_ metrics: ZTronSearchFieldMetrics, showing part: RowPart, areaWidth: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(tokens.enumerated()), id: \.element.id) { index, token in
                Group {
                    if part == .tokens {
                        tokenChip(token, metrics, areaWidth: areaWidth)
                    } else {
                        tokenShape(token, metrics, areaWidth: areaWidth, isSelected: false).hidden()
                    }
                }
                .padding(.leading, index == 0 ? metrics.tokenLeadingInset : metrics.tokenSpacing)
                .padding(.top, metrics.tokenTop(forLabelHeight: tokenLabelHeight))
            }
            input(metrics, isLive: part == .input)
        }
    }

    /// The text input. A SwiftUI `TextField` takes whatever width it is offered, so a hidden
    /// copy of what it shows gives it the least width it needs: the text, or the placeholder
    /// while there is none. It takes what is left of the text area beyond that, as the
    /// reference's editor does, so that a touch past the end of the text places the caret
    /// there (`inputTakesRemainingWidth`). Its vertical place is the sampled baseline, not a
    /// guess at the input's own height.
    ///
    /// The input always holds the sentinel, so its own placeholder never shows: the visible
    /// placeholder is text drawn over it, on the same baseline. The input still carries the
    /// prompt, which is what assistive technologies read as its placeholder.
    private func input(_ metrics: ZTronSearchFieldMetrics, isLive: Bool) -> some View {
        let showsPlaceholder = !hasContent
        let room: CGFloat = text.isEmpty ? (tokens.isEmpty ? 0 : metrics.caretRoomAfterToken) : metrics.caretRoomAfterText
        let spacing: CGFloat = tokens.isEmpty || text.isEmpty ? 0 : metrics.tokenTextSpacing
        let takesRemainingWidth = Self.inputTakesRemainingWidth(layoutDirection: layoutDirection, canClampCaret: Self.canClampCaret)
        let place = (showsPlaceholder ? promptText : Text(verbatim: text))
            .font(textFont(metrics))
            .lineLimit(1)
            .fixedSize()
            .hidden()
            .padding(.trailing, room)
            .frame(maxWidth: takesRemainingWidth ? .infinity : nil, alignment: .topLeading)
            .frame(height: metrics.fieldHeight, alignment: .top)
        return Group {
            if isLive {
                place
                    .overlay(alignment: .topLeading) {
                        textField(metrics)
                            .alignmentGuide(.top) { $0[.firstTextBaseline] - metrics.baseline }
                    }
                    .overlay(alignment: .topLeading) {
                        placeholder(metrics)
                            .opacity(showsPlaceholder ? 1 : 0)
                            .alignmentGuide(.top) { $0[.firstTextBaseline] - metrics.baseline }
                    }
                    .overlay(editingGate)
            } else {
                place
            }
        }
        .padding(.leading, spacing)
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
            .foregroundColor(ZTronSearchColor.placeholderText.color)
            .lineLimit(1)
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityRepresentation { EmptyView() }
    }

    private var promptText: Text {
        prompt ?? ZTronSearchFieldStrings.search
    }

    private func textField(_ metrics: ZTronSearchFieldMetrics) -> some View {
        Group {
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                TextField("", text: inputBinding, selection: inputSelectionBinding, prompt: promptText)
            } else {
                TextField("", text: inputBinding, prompt: promptText)
            }
        }
        .textFieldStyle(.plain)
        .font(textFont(metrics))
        .foregroundColor(.primary)
        // A selected token is the selection: the reference shows no caret then.
        .tint(selection.isEmpty ? nil : Color.clear)
        .focused($isFocused)
        .submitLabel(configuration.returnKey.submitLabel)
        .disableAutocorrection(true)
        .zTronKeyboard(configuration.keyboard, content: configuration.textContent)
        .disabled(!isEnabled)
        .onSubmit(submitted)
        .zTronDeleteKey { deleteKeyPressed() }
        // A touch on the input places its caret and, as any touch outside the tokens,
        // deselects a selected token.
        .simultaneousGesture(TapGesture().onEnded(tappedInput))
        .accessibilityAddTraits(.isSearchField)
        .accessibilityLabel(promptText)
        .accessibilityValue(Text(verbatim: accessibilityValue))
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
        perform { $0.inputChanged(to: raw, sentinelsGiven: given, policies: policies) }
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

    /// When the host supplies an editing policy, a tap on the input lands on this gate first,
    /// which asks the policy and only then focuses the input, so a denial shows no focus
    /// flicker. Focus that arrives another way (the host's `.focused` binding) is put to the
    /// policy by the core as it arrives, as `becomeFirstResponder` asks
    /// `textFieldShouldBeginEditing`; the input itself is never disabled for it (C1-s04-ui-10).
    @ViewBuilder private var editingGate: some View {
        if configuration.editingPolicy != nil && !core.isEditing {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: requestFocus)
        }
    }

    /// A token as it is drawn: icon, label and rounded background.
    private func tokenShape(_ token: ZTronSearchToken<Schema>, _ metrics: ZTronSearchFieldMetrics, areaWidth: CGFloat, isSelected: Bool) -> some View {
        let fill = isSelected
            ? ZTronSearchColor.tokenSelectedFill.color
            : (configuration.tokenBackground ?? ZTronSearchColor.tokenFill.color)
        return HStack(alignment: .firstTextBaseline, spacing: metrics.tokenIconSpacing) {
            if let systemImage = token.systemImage {
                tokenIcon(systemImage, metrics)
            }
            Text(token.text)
                .font(tokenFont(metrics))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .foregroundColor((isSelected ? ZTronSearchColor.tokenSelectedText : ZTronSearchColor.tokenText).color)
        .padding(.horizontal, metrics.tokenHorizontalPadding)
        .frame(height: metrics.tokenHeight(forLabelHeight: tokenLabelHeight))
        .frame(maxWidth: max(0, metrics.tokenWidthLimitShare * areaWidth + metrics.tokenWidthLimitExtra))
        .background(RoundedRectangle(cornerRadius: metrics.tokenCornerRadius, style: .continuous).fill(fill))
        .fixedSize(horizontal: true, vertical: false)
    }

    /// A token's icon: the symbol at the small scale, at the label's point size. That is what
    /// the reference shows, pixel for pixel, although the image it holds is the regular one.
    ///
    /// It is drawn as text. An `Image` of a one-layer symbol in a plain color is drawn as a
    /// vector shape, whose edges are antialiased a shade differently from the rasterized
    /// symbol the reference shows; inside `Text` the symbol is rasterized the same way.
    private func tokenIcon(_ name: String, _ metrics: ZTronSearchFieldMetrics) -> some View {
        Text(Image(systemName: name))
            .font(tokenFont(metrics))
            .imageScale(.small)
    }

    /// A token on screen: drawn, faded where an edge of the text area cuts it, tappable, and
    /// one accessibility element with the token's label, as in the reference's tree.
    private func tokenChip(_ token: ZTronSearchToken<Schema>, _ metrics: ZTronSearchFieldMetrics, areaWidth: CGFloat) -> some View {
        let isSelected = selection.contains(token.id)
        return tokenShape(token, metrics, areaWidth: areaWidth, isSelected: isSelected)
            .zTronPart(.token(token.id))
            .mask(edgeFade(metrics, areaWidth: areaWidth))
            .accessibilityRepresentation { EmptyView() }
            .overlay(
                // The reference selects a token from a touch on its leading half; a touch on
                // the trailing half does nothing at all.
                HStack(spacing: 0) {
                    Color.clear.contentShape(Rectangle()).onTapGesture { tappedToken(token.id) }
                    Color.clear.contentShape(Rectangle()).onTapGesture {}
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(token.text))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            )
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
        if outcome.selectionChanged {
            let selection = next.hostSelection(policies: policies)
            for observer in configuration.onSelectionChanged { observer(selection) }
        }
        if outcome.resignsFocus { isFocused = false }
        if outcome.takesFocus { requestFocus() }
        if outcome.cancelled {
            for action in configuration.onSearchCancel { action() }
        }
    }

    /// The bindings changed from outside the field. A conversion the host made through them
    /// (a token appended, the text cleared) is applied as `textToToken` applies its own: the
    /// token selected where the reference selects it, the selection reported.
    private func synchronize() {
        var next = core
        let outcome = next.adopt(text: text, tokens: tokens, selection: selection, policies: policies)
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

    private func tappedOutsideTokens() {
        tappedInput()
        requestFocus()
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

/// What the inner input holds, as a preference (see `ZTronSearchField.body`).
private struct ZTronSearchInputKey: PreferenceKey {
    static var defaultValue: String { "" }

    static func reduce(value: inout String, nextValue: () -> String) {
        value = nextValue()
    }
}

/// The laid-out width of the Cancel button's title.
private struct ZTronCancelTitleWidthKey: PreferenceKey {
    static var defaultValue: CGFloat { 0 }

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// The laid-out height of a token label's line (see `ZTronSearchField.tokenLabelProbe`).
private struct ZTronTokenLabelHeightKey: PreferenceKey {
    static var defaultValue: CGFloat? { nil }

    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        if let next = nextValue() { value = next }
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
    /// The accessibility label of the clear button: the reference calls it "Clear text".
    static var clearText: Text { Text("Clear text", bundle: .module) }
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
