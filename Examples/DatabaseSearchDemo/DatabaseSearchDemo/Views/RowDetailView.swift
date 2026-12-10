import SwiftUI
import ZTronSearchEngine

/// One hit: the columns of its row the demo reads, each read as a localization key with what it
/// resolves to in each language, why it matched, and the document the engine indexed.
struct RowDetailView: View {
    let result: CatalogResult
    let strings: CatalogStrings?
    let language: String

    var body: some View {
        List {
            Section("Row") {
                LabeledContent("Table") { Text(identifier: result.table.rawValue) }
                LabeledContent("rowid", value: result.row.map { String($0.rowID) } ?? "–")
                LabeledContent("SearchableID") { Text(identifier: result.id.rawValue) }
            }

            Section {
                ForEach(result.table.columns) { column in
                    ColumnView(column: column, value: result.row?.value(of: column.name), strings: strings)
                }
            } header: {
                Text("Fields as localization keys")
            } footer: {
                Text(note: "Values are looked up in the \(CatalogStrings.table) table, the string catalog as the build compiled it. The engine indexes the strings a key resolves to, never the key itself.")
            }

            Section("Match") {
                LabeledContent("Score", value: result.hit.score.formatted(.number.precision(.fractionLength(4))))
                LabeledContent("Channels", value: result.hit.channels.map(\.rawValue).sorted().joined(separator: ", "))
                LabeledContent("Field", value: result.hit.matchedField?.label ?? "–")
                LabeledContent("Language", value: result.hit.matchedLanguage ?? "–")
                if let snippet = result.matchedSnippet() {
                    Text(snippet)
                        .font(.callout)
                }
            }

            if let document = result.document {
                Section {
                    DocumentField(label: "title", value: document.title)
                    DocumentField(label: "keywords", value: Self.joined(document.keywords))
                    DocumentField(label: "caption", value: document.caption)
                    DocumentField(label: "text", value: document.text.isEmpty ? nil : document.text.replacingOccurrences(of: "\n", with: " · "))
                    DocumentField(label: "localizedAlt", value: Self.joined(document.localizedAlt))
                } header: {
                    Text("Indexed document (\(document.language ?? "no single language"))")
                } footer: {
                    Text("What the engine projected from the row under the active language. Other languages feed localizedAlt.")
                }
            }
        }
        .navigationTitle(result.headline(strings: strings, language: language))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The values of a multi-valued field on one line, each without the spaces and line breaks
    /// around it (a caption among them may end with a line break); `nil` when there are none.
    private static func joined(_ values: [String]) -> String? {
        values.isEmpty ? nil : values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: " · ")
    }
}

private struct ColumnView: View {
    let column: CatalogColumn
    let value: String?
    let strings: CatalogStrings?
    /// Wide enough for a two-letter code at every text size.
    @ScaledMetric(relativeTo: .caption) private var codeWidth: CGFloat = 22
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // The column's name and its role side by side, or the role under the name at the
            // accessibility sizes, where beside the role the name would have to shrink to keep
            // to its one line.
            let header = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
            header {
                Text(column.name)
                    .font(.headline.monospaced())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if !dynamicTypeSize.isAccessibilitySize {
                    Spacer()
                }
                Text(role)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let value {
                // Wrapped after its dots where it can (at the largest sizes a part longer than a
                // line still breaks inside it); the menu copies the value as stored.
                Text(identifier: value)
                    .font(.footnote.monospaced())
                    .contextMenu {
                        Button("Copy", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = value
                        }
                    }
                ForEach(resolutions, id: \.language) { resolution in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(resolution.language)
                            .font(.caption.monospaced().weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: codeWidth, alignment: .leading)
                        Text(resolution.string ?? "not in the catalog")
                            .font(.callout)
                            .foregroundStyle(resolution.string == nil ? .secondary : .primary)
                    }
                }
                Text(outcome(of: value))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("NULL")
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private var role: String {
        let treatment = switch column.treatment {
        case .key: "key"
        case .keyOrText: "key or text"
        }
        guard let field = column.role else { return "\(treatment) · context, not indexed" }
        return "\(treatment) · \(field.label)"
    }

    /// The string of the value in each language, without the spaces and line breaks around it:
    /// some captions end with a line break (in the sample, the English ones of VISUAL_MEDIA#635
    /// and #1047), which would add an empty line.
    private var resolutions: [(language: String, string: String?)] {
        guard let strings, let value else { return [] }
        return strings.languages.map {
            ($0, strings.string(forKey: value, language: $0)?.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private func outcome(of value: String) -> String {
        guard column.role != nil else { return "Shown for context only." }
        let translated = strings?.isTranslated(value) ?? false
        switch column.treatment {
        case .key:
            return translated ? "Indexed through its strings." : "Missing from the catalog: the field indexes nothing."
        case .keyOrText:
            return translated ? "Translated, so read as a key and indexed through its strings." : "Not translated, so read as text and indexed as written."
        }
    }
}

private extension Text {
    /// A note naming a file whose name carries a zero-width space after its dot, so that a
    /// narrow line breaks the name there rather than behind a hyphen ("xc-strings"); VoiceOver
    /// reads the note without it.
    init(note: String) {
        self = Text(note).accessibilityLabel(note.replacingOccurrences(of: "\u{200B}", with: ""))
    }
}

private struct DocumentField: View {
    let label: String
    let value: String?

    var body: some View {
        LabeledContent {
            // A value that fits beside the label sits at the trailing edge whatever its
            // alignment; a longer one, such as a caption, goes under the label, where its lines
            // read from the leading edge, as the label's do. It goes without the spaces and line
            // breaks around it: a line break that ends a caption would add an empty line.
            Text(value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "–")
                .font(.callout)
                .foregroundStyle(value == nil ? .secondary : .primary)
                .multilineTextAlignment(.leading)
        } label: {
            // One line: a field name broken over two would take a hyphen it does not have.
            Text(label)
                .font(.callout.monospaced())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }
}

/// How the demo is put together.
struct AboutView: View {
    let counts: [CatalogTable: Int]
    let languages: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Data") {
                    LabeledContent("Database") { Text(identifier: "ztron_dump.sqlite3") }
                    LabeledContent("Strings", value: languages.isEmpty ? CatalogStrings.table : "\(CatalogStrings.table) (\(languages.joined(separator: ", ")))")
                    Text(note: "By default the data is a sample: a tenth of the ZTron dump's tools and visual media, every row above them, and the entries of ZombieTron's Localizable.\u{200B}xcstrings they use. The build makes the database and compiles the catalog into the app; the database is opened read-only and indexed in memory at launch.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section {
                    ForEach(CatalogTable.allCases) { table in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Label(table.rawValue.breakableAtSeparators, systemImage: table.systemImage)
                                    .font(.headline)
                                    .accessibilityLabel(table.rawValue)
                                Spacer()
                                Text(counts[table].map { "\($0.formatted()) rows" } ?? "–")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            ForEach(table.columns) { column in
                                Text(describe(column))
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                } header: {
                    Text("Table sources")
                } footer: {
                    Text("A key column is a localization key (.localizedKey). A key-or-text column is a key when the catalog translates it and text otherwise (.perRow): game, studio, map and tab names, nearly all stored as plain names the catalog does not translate. The gallery of a visual media row, shown for context only, is read the same way, though nearly all its values are dotted keys.")
                }
                Section("Table filter") {
                    Text("Every row of a table source has the table's kind, so the filter is the query's kinds. Passthrough: kinds = nil, no constraint. Tables included: kinds = those tables. Every table excluded: kinds = [], nothing matches. With an empty query, Passthrough matches nothing, while a set of tables lists every row of those tables, in the order of their IDs.")
                        .font(.footnote)
                }
                Section("Languages") {
                    Text("Keys are resolved in every language of the catalog. The active language feeds the main fields and the strings shown; the others feed the low-weight localizedAlt field, so a query in either language finds the row.")
                        .font(.footnote)
                }
            }
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func describe(_ column: CatalogColumn) -> String {
        let treatment = column.treatment == .key ? "key" : "key or text"
        guard let role = column.role else { return "\(column.name): \(treatment), context only" }
        return "\(column.name) → \(role.label), \(treatment)"
    }
}
