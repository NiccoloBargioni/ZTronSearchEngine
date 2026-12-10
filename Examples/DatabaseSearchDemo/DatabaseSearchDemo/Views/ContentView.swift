import Accessibility
import SwiftUI
import ZTronSearchEngine
import ZTronSearchEngineUI

struct ContentView: View {
    @StateObject private var model = SearchModel()
    /// The field's tokens. The table filter lives in its own bar, so the field never holds any.
    @State private var tokens: [ZTronSearchToken<CatalogSchema>] = []
    @State private var showsAbout = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZTronSearchField(text: $model.text, tokens: $tokens, prompt: Text("Games, maps, tools, visual media"))
                    .padding(.horizontal, 8)
                    .padding(.top, 4)
                TableFilterBar(filter: $model.filter, counts: model.rowCounts)
                    .padding(.vertical, 8)
                Divider()
                ResultsView(model: model)
            }
            .navigationTitle("ZTron DB Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    LanguageMenu(model: model)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showsAbout = true
                    } label: {
                        Label("About this demo", systemImage: "info.circle")
                    }
                }
            }
            .navigationDestination(for: CatalogResult.self) { result in
                RowDetailView(result: result, strings: model.strings, language: model.displayLanguage)
            }
            .sheet(isPresented: $showsAbout) {
                AboutView(counts: model.rowCounts, languages: model.strings?.languages ?? [])
            }
        }
        .task { await model.start() }
    }
}

// MARK: - Language

private struct LanguageMenu: View {
    @ObservedObject var model: SearchModel

    var body: some View {
        Menu {
            Picker("Search language", selection: Binding(get: { model.language }, set: { model.setLanguage($0) })) {
                ForEach(SearchLanguage.allCases) { language in
                    Text(language.title).tag(language)
                }
            }
        } label: {
            // A toolbar shows a Label's icon only; the language code is the point here.
            HStack(spacing: 4) {
                Image(systemName: "globe")
                if !model.displayLanguage.isEmpty {
                    Text(model.displayLanguage.uppercased())
                        .font(.subheadline.weight(.semibold))
                }
            }
        }
        // One rebuild at a time: the menu waits until the index is ready.
        .disabled(model.status != .ready)
        .accessibilityLabel("Search language")
        .accessibilityValue(value)
    }

    /// The menu's choice and, for System, the language it resolves to: "System, Italiano".
    /// During a rebuild, the language being indexed.
    private var value: String {
        guard model.language == .system,
              let resolved = SearchLanguage(code: model.pendingLanguage ?? model.displayLanguage) else {
            return model.language.title
        }
        return "\(model.language.title), \(resolved.title)"
    }
}

// MARK: - Results

private struct ResultsView: View {
    @ObservedObject var model: SearchModel

    var body: some View {
        Group {
            switch model.status {
            case .loading:
                ProgressView("Indexing the dump…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                ContentUnavailableView("The dump could not be searched", systemImage: "exclamationmark.triangle", description: Text(message))
            case .ready, .reindexing:
                content
                    .overlay(alignment: .top) {
                        if model.status == .reindexing {
                            Label("Reindexing in \(Self.name(of: model.pendingLanguage ?? model.displayLanguage))…", systemImage: "arrow.triangle.2.circlepath")
                                .font(.footnote)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(.regularMaterial, in: Capsule())
                                .padding(.top, 8)
                        }
                    }
            }
        }
        // VoiceOver hears what the overlay shows.
        .onChange(of: model.status) { old, new in
            if new == .reindexing {
                AccessibilityNotification.Announcement("Reindexing in \(Self.name(of: model.pendingLanguage ?? model.displayLanguage))").post()
            } else if old == .reindexing, new == .ready {
                AccessibilityNotification.Announcement("Reindexed in \(Self.name(of: model.displayLanguage))").post()
            }
        }
    }

    /// "English" for "en"; the code itself for a language the menu does not offer.
    static func name(of code: String) -> String {
        SearchLanguage(code: code)?.title ?? code
    }

    @ViewBuilder
    private var content: some View {
        if model.filter.kinds?.isEmpty == true {
            ContentUnavailableView(
                "Every table is excluded",
                systemImage: "line.3.horizontal.decrease.circle",
                description: Text("Include a table, or turn on Passthrough to let every table through.")
            )
        } else if !model.hasText && model.filter.isPassthrough {
            // During a rebuild the examples are those of the language being indexed: a query
            // made meanwhile waits for that index.
            IntroView(counts: model.rowCounts, language: model.pendingLanguage ?? model.displayLanguage) { model.text = $0 }
        } else if model.results.isEmpty {
            if model.isSearching {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let kinds = model.filter.kinds, kinds.count < CatalogTable.allCases.count {
                // The filter may be what hides the hits: say so, and offer every table.
                let excluded = CatalogTable.allCases.filter { !kinds.contains($0) }
                ContentUnavailableView {
                    Label("No Results in \(Self.names(TableFilter.ordered(kinds)))", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text("The table filter excludes \(Self.names(excluded)).")
                } actions: {
                    Button("Search Every Table") {
                        model.filter.isPassthrough = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                ContentUnavailableView.search(text: model.text)
            }
        } else {
            List {
                Section {
                    ForEach(model.results) { result in
                        NavigationLink(value: result) {
                            ResultRow(result: result, strings: model.strings, language: model.displayLanguage)
                        }
                    }
                    if model.hasMore {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                        .onAppear { model.loadNextPage() }
                    }
                } header: {
                    Text(header)
                }
            }
            .listStyle(.plain)
            .scrollDismissesKeyboard(.interactively)
            // A new list for every query, so its hits are shown from the top; pages of the same
            // query extend the same list. A language rebuild keeps the list of an answered
            // query, with its rows where they are, until the search that closes the rebuild; a
            // pick made before the query is answered clears the rows at once, as a query or a
            // filter changed during the rebuild does.
            .id(model.revision)
        }
    }

    private var header: String {
        let count = model.results.count
        // Nothing to match (an empty field, or only punctuation) under a table filter: the
        // engine lists every row the filter lets through. They all have the same lexical score,
        // so they come in the order of their IDs, and no field matched.
        if let kinds = model.filter.kinds, model.results.allSatisfy({ $0.hit.matchedField == nil }) {
            let rows = kinds.reduce(0) { $0 + (model.rowCounts[$1] ?? 0) }
            return "\(count.formatted()) of \(rows.formatted()) rows · no text to match, listed by ID"
        }
        return "\(count.formatted())\(model.hasMore ? "+" : "") \(count == 1 ? "hit" : "hits")"
    }

    /// "Games", "Games and Maps", "Games, Maps and Tools".
    static func names(_ tables: [CatalogTable]) -> String {
        let titles = tables.map(\.title)
        guard let last = titles.last else { return "" }
        guard titles.count > 1 else { return last }
        return titles.dropLast().joined(separator: ", ") + " and " + last
    }
}

private struct ResultRow: View {
    let result: CatalogResult
    let strings: CatalogStrings?
    let language: String
    /// Grows with the text, so a large symbol does not spill into the headline.
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 28
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Characters a matched line too long for its lines keeps at most before its match, so the
    /// match falls within them: fewer at the first two accessibility sizes, and none from the
    /// third, where the match starts the line. By an estimate with SF Pro's advances over every
    /// word of the sample's captions, about 5,300 in English and 5,500 in Italian, these keep
    /// every match of a snippet or a headline in sight on a 375-point and a 402-point iPhone. (In
    /// the whole dump, about ten times larger, 13 matches of long words, mostly Italian, lose a
    /// letter at the largest sizes on a 375-point iPhone.)
    private var snippetLead: Int {
        switch dynamicTypeSize {
        case ..<DynamicTypeSize.accessibility1: 32
        case ..<DynamicTypeSize.accessibility3: 8
        default: 0
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: result.table.systemImage)
                .foregroundStyle(.tint)
                .frame(width: iconWidth)
                // The row's last line names the table.
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                headline
                if let context = result.context(strings: strings, language: language) {
                    Text(context)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if result.hit.matchedField != result.headlineField, let line = result.matchedLine(lead: snippetLead) {
                    MatchedLineView(line: line, lines: 2, style: .footnote)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Text(identifier: result.table.rawValue + " · " + result.matchDescription)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var headline: some View {
        if result.hit.matchedField != nil, result.hit.matchedField == result.headlineField,
           let line = result.matchedLine(lead: snippetLead) {
            MatchedLineView(line: line, lines: 3, style: .body)
        } else if result.headlineIsMissingKey(strings: strings) {
            // A key the catalog lacks: shown as the key it is.
            Text(identifier: result.headline(strings: strings, language: language))
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(3)
        } else {
            Text(result.headline(strings: strings, language: language))
                .lineLimit(3)
        }
    }
}

/// A matched line in at most `lines` lines: whole when it fits them, else from a little before
/// its match, so the match stays in sight either way.
///
/// `ViewThatFits` measures the whole line at the row's width against `lines` lines and a half
/// of `style` at the current text size: a line that wraps to `lines` lines fits, and one that
/// takes one more does not. `style` is the text style the line is shown in.
private struct MatchedLineView: View {
    let line: MatchedLine
    let lines: Int
    let style: UIFont.TextStyle
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if let windowed = line.windowed {
            ProposedHeight(height: height) {
                ViewThatFits(in: .vertical) {
                    Text(line.whole)
                        .lineLimit(nil)
                    // VoiceOver reads the whole line, as it reads a line cut at its last line.
                    Text(windowed)
                        .lineLimit(lines)
                        .accessibilityLabel(Text(line.whole))
                }
            }
        } else {
            Text(line.whole)
                .lineLimit(lines)
        }
    }

    private var height: CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        return UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).lineHeight * (CGFloat(lines) + 0.5)
    }
}

/// Proposes `height` to its one subview, whatever height it is offered, and takes the size the
/// subview picks. A List row offers no height, and `ViewThatFits` needs one to measure against.
private struct ProposedHeight: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: height)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: height))
    }
}

/// What the screen shows before anything is typed.
private struct IntroView: View {
    let counts: [CatalogTable: Int]
    /// The catalog language the index reads its keys in.
    let language: String
    let search: (String) -> Void

    /// The search-label example comes in the active language: the English labels say "teddy
    /// bear" and the Italian ones "orsacchiotto". (With Italian active, "teddy bear" finds the
    /// English labels only through the low-weight field of the other language, with a caption
    /// about Bear Lake among them.)
    private var examples: [(query: String, shows: String)] {
        [
            ("kino der toten", "a map name the catalog does not translate, found as written: the maps, a tool named after them, the tools found on them, and the captions that mention them"),
            ("carne infetta", "the Italian string of a tool key, found from any language"),
            ("meat is murder", "the English string of the same key"),
            language == "it"
                ? ("orsacchiotto", "search labels of visual media, in Italian")
                : ("teddy bear", "search labels of visual media"),
            ("treyarch", "a studio, through the keywords of its games"),
        ]
    }

    var body: some View {
        List {
            Section {
                ForEach(CatalogTable.allCases) { table in
                    LabeledContent {
                        Text(counts[table].map { $0.formatted() } ?? "–")
                            .monospacedDigit()
                    } label: {
                        Label(table.rawValue.breakableAtSeparators, systemImage: table.systemImage)
                            .accessibilityLabel(table.rawValue)
                    }
                }
            } header: {
                Text("Indexed rows")
            } footer: {
                Text("Every field is read as a localization key of ZombieTron's catalog. With Passthrough on, a query searches every table; tap a table to include or exclude it. With a table filter on, an empty query lists every row of the included tables.")
            }
            Section("Try") {
                ForEach(examples, id: \.query) { example in
                    Button {
                        search(example.query)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            // One line, shrunk if need be: a query wrapped inside a word would
                            // show a hyphen it does not have ("orsac-chiotto").
                            Text(example.query)
                                .font(.body.monospaced())
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                            Text(example.shows)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
    }
}

#Preview {
    ContentView()
}
