import SwiftUI
import ZTronSearchEngine

/// What a result row shows, worked out from the indexed document and the stored row.
extension CatalogResult {
    /// The line that names the row: the title the engine indexed, else the caption, else the
    /// search label of a visual media row, else what `String(localized:)` shows for the stored
    /// name.
    func headline(strings: CatalogStrings?, language: String) -> String {
        if let title = Self.shown(document?.title) { return title }
        if let caption = Self.shown(document?.caption) { return caption }
        if let label = searchLabel { return label }
        if let name = row?.values.first ?? nil {
            return strings?.display(name, language: language) ?? name
        }
        return id.rawValue
    }

    /// The field the headline comes from; `nil` when it is the stored name.
    var headlineField: SearchField? {
        if Self.shown(document?.title) != nil { return .title }
        if Self.shown(document?.caption) != nil { return .caption }
        if searchLabel != nil { return .keywords }
        return nil
    }

    /// A title or caption as a headline shows it, without the spaces and line breaks around it:
    /// some captions end with a line break (in the sample, the English ones of VISUAL_MEDIA#635
    /// and #1047), which would add an empty line to the row. `nil` when nothing is left.
    private static func shown(_ string: String?) -> String? {
        guard let trimmed = string?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    /// `true` when the headline is a stored key the catalog has no string for, shown as
    /// `String(localized:)` shows a missing key: the key itself.
    func headlineIsMissingKey(strings: CatalogStrings?) -> Bool {
        guard headlineField == nil, let name = row?.values.first ?? nil,
              table.columns.first?.treatment == .key else { return false }
        return !(strings?.isTranslated(name) ?? false)
    }

    /// The indexed search label of a visual media row. Its name rarely resolves (in the sample,
    /// 5 rows of 283) and 5 captions are missing; one of those rows, VISUAL_MEDIA#2205, has its
    /// label and nothing else.
    private var searchLabel: String? {
        guard table == .visualMedia, let keywords = document?.keywords, !keywords.isEmpty else { return nil }
        return keywords.joined(separator: ", ")
    }

    /// Where the row sits in the dump: studio, game, tab, map, tool.
    func context(strings: CatalogStrings?, language: String) -> String? {
        guard let row else { return nil }
        func shown(_ column: String) -> String? {
            guard let value = row.value(of: column), !value.isEmpty else { return nil }
            return strings?.display(value, language: language) ?? value
        }
        let parts: [String?]
        switch table {
        case .game: parts = [shown("studio")]
        case .map: parts = [shown("game")]
        case .tool: parts = [shown("tab"), shown("map"), shown("game")]
        case .visualMedia: parts = [shown("tool"), shown("map"), shown("game")]
        }
        let line = parts.compactMap { $0 }.joined(separator: " · ")
        return line.isEmpty ? nil : line
    }

    /// The line of the matched surface that holds the first match, with the matched words
    /// highlighted. A surface keeps one value per line, so the line is one value of a
    /// multi-valued surface (keywords, other languages), one of the joined text columns, or one
    /// line of a caption.
    ///
    /// The line comes whole and, when its first match sits further in than `lead` characters,
    /// also shown from a little before the match, after an ellipsis (see
    /// ``windowStart(in:match:lead:)``). A row shows it whole when it fits the row's lines, and
    /// from near the match otherwise, so the match stays in sight.
    func matchedLine(lead: Int) -> MatchedLine? {
        guard let field = hit.matchedField, let surface = document?.surface(for: field), !surface.isEmpty else { return nil }
        let ranges = hit.highlights.filter { $0.lowerBound >= surface.startIndex && $0.upperBound <= surface.endIndex && !$0.isEmpty }
        guard let first = ranges.min(by: { $0.lowerBound < $1.lowerBound }),
              let containing = surface.split(separator: "\n", omittingEmptySubsequences: false)
                  .first(where: { $0.startIndex <= first.lowerBound && first.upperBound <= $0.endIndex }) else {
            return MatchedLine(whole: Self.highlighting(surface.split(separator: "\n").first ?? Substring(surface), ranges: ranges), windowed: nil)
        }
        let whole = Self.highlighting(containing, ranges: ranges)
        guard containing.distance(from: containing.startIndex, to: first.lowerBound) > lead else {
            return MatchedLine(whole: whole, windowed: nil)
        }
        let start = Self.windowStart(in: containing, match: first.lowerBound, lead: lead)
        return MatchedLine(whole: whole, windowed: AttributedString(MatchedLine.ellipsis) + Self.highlighting(containing[start...], ranges: ranges))
    }

    /// The matched line from a little before its match when `lead` is given and the match sits
    /// further in, else whole: see ``matchedLine(lead:)``.
    func matchedSnippet(lead: Int? = nil) -> AttributedString? {
        guard let line = matchedLine(lead: lead ?? .max) else { return nil }
        return line.windowed ?? line.whole
    }

    /// Where a line shown from before its match starts: at the first word that starts at most
    /// `lead` characters before `match`, else at `match` itself. A word starts after whitespace.
    ///
    /// The window never starts further back than `lead`: going back to the start of the word
    /// that `lead` falls in instead could add a long word ahead of the match and push it out of
    /// the row. When no word starts within the lead, as always at a lead of 0, the window starts
    /// at the match, which may sit inside a word, after a hyphen or an apostrophe: "…Punch." in
    /// "Pack-a-Punch.", "…edificio" in "dell’edificio". `match` must sit more than `lead`
    /// characters into `line`.
    static func windowStart(in line: Substring, match: String.Index, lead: Int) -> String.Index {
        let back = line.index(match, offsetBy: -lead)
        if !line[back].isWhitespace, line[line.index(before: back)].isWhitespace { return back }
        let window = line[back..<match]
        guard let space = window.firstIndex(where: \.isWhitespace),
              let word = window[space...].firstIndex(where: { !$0.isWhitespace }) else { return match }
        return word
    }

    /// `title · en · lexical`: which field and language of the document matched, and through
    /// which channels. A row listed for an empty query matched no field.
    var matchDescription: String {
        var parts = [hit.matchedField.map(\.label) ?? "listed"]
        if let language = hit.matchedLanguage { parts.append(language) }
        parts.append(hit.channels.map(\.rawValue).sorted().joined(separator: "+"))
        return parts.joined(separator: " · ")
    }

    /// `text` with the parts of it inside `ranges` in bold on a tinted background.
    static func highlighting(_ text: Substring, ranges: [Range<String.Index>]) -> AttributedString {
        var result = AttributedString()
        var cursor = text.startIndex
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            guard range.lowerBound >= cursor, range.upperBound <= text.endIndex else { continue }
            result += AttributedString(String(text[cursor..<range.lowerBound]))
            var match = AttributedString(String(text[range]))
            match.inlinePresentationIntent = .stronglyEmphasized
            match.backgroundColor = Color.yellow.opacity(0.35)
            result += match
            cursor = range.upperBound
        }
        result += AttributedString(String(text[cursor...]))
        return result
    }
}

/// The line of a document that holds its first match, as a result row may show it.
struct MatchedLine: Equatable {
    /// What a line shown from near its match starts with: an ellipsis and a word joiner
    /// (U+2060), which keeps the ellipsis on the line of the word after it. A line may break
    /// after a bare ellipsis, and at the largest text sizes, where the match starts the line and
    /// a long word does not fit beside the ellipsis, it does: the ellipsis takes the first line
    /// alone and the word runs past the last.
    static let ellipsis = "…\u{2060}"

    /// The whole line.
    let whole: AttributedString
    /// The line from a word shortly before its first match, after an ellipsis; `nil` when the
    /// match sits close enough to the start that the whole line shows it anyway.
    let windowed: AttributedString?
}

extension SearchField {
    /// The name of the field, as the engine spells it.
    var label: String { rawValue }
}

extension String {
    /// The string with a zero-width space after every `.`, `_` and `+`, and between a lowercase
    /// and an uppercase letter, for showing a key or an identifier. SwiftUI wraps a word too
    /// long for its line by breaking it anywhere, behind a hyphen the word does not have
    /// ("polar.peak.coin.ma-chine", "localized-Alt"), and a key is one long word; with these, it
    /// breaks after a separator, or where a camel-case word starts, instead. For display only:
    /// copy, compare and speak the string itself.
    var breakableAtSeparators: String {
        var result = ""
        result.reserveCapacity(utf8.count)
        var previous: Character?
        for character in self {
            if let previous, previous.isLowercase, character.isUppercase { result.append("\u{200B}") }
            result.append(character)
            if character == "." || character == "_" || character == "+" { result.append("\u{200B}") }
            previous = character
        }
        return result
    }
}

extension Text {
    /// A key or an identifier as a row shows it: breakable after its separators (see
    /// ``Swift/String/breakableAtSeparators``), and read by VoiceOver as written.
    init(identifier: String) {
        self = Text(identifier.breakableAtSeparators).accessibilityLabel(identifier)
    }
}
