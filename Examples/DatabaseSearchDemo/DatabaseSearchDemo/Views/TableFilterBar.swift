import SwiftUI

/// The table filter: a Passthrough chip, then one chip per table that includes or excludes it.
///
/// While Passthrough is on, the table chips are dimmed: their choice is kept but bypassed. Tapping
/// a table chip turns Passthrough off and toggles that table; a long press offers "Only …".
struct TableFilterBar: View {
    @Binding var filter: TableFilter
    let counts: [CatalogTable: Int]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            // Wrapped, the chips and the summary would leave the results no room above the
            // keyboard at these sizes: one line each, scrolling sideways together.
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    // At their ideal width, like the summary: otherwise, while the row counts
                    // load, the chips were offered less and cut Passthrough's title.
                    HStack(spacing: 8) { chips }
                        .fixedSize()
                    summary
                        .fixedSize()
                }
                .padding(.horizontal, 16)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                FlowLayout(spacing: 8, lineSpacing: 8) { chips }
                summary
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            // At the leading edge even when the chips take less than the width: before the row
            // counts load, on an iPad, in landscape.
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The constraint the engine receives, spelled out.
    private var summary: some View {
        Text(filter.summary)
            .font(.caption.monospaced())
            .foregroundStyle(.secondary)
            .animation(nil, value: filter)
    }

    @ViewBuilder
    private var chips: some View {
        HStack(spacing: 8) {
            FilterChip(
                title: "Passthrough",
                systemImage: filter.isPassthrough ? "arrow.right.circle.fill" : "arrow.right.circle",
                style: filter.isPassthrough ? .selected : .unselected
            ) {
                filter.isPassthrough.toggle()
            }
            .accessibilityValue(filter.isPassthrough ? "On" : "Off")
            .accessibilityHint(filter.isPassthrough ? "Applies the table choice again." : "Lets every table through, unfiltered.")

            Rectangle()
                .fill(.separator)
                .frame(width: 1, height: 22)
                .accessibilityHidden(true)
        }

        ForEach(CatalogTable.allCases) { table in
            tableChip(table)
        }
    }

    private func tableChip(_ table: CatalogTable) -> some View {
        let included = filter.included.contains(table)
        // The chip keeps drawing its choice while Passthrough bypasses it; so does the value.
        let choice = included ? "Included" : "Excluded"
        let state = filter.isPassthrough ? "\(choice), bypassed by Passthrough" : choice
        let rows = counts[table].map { $0 == 1 ? "1 row" : "\($0.formatted()) rows" }
        let change = included ? "Excludes \(table.title)" : "Includes \(table.title)"
        return FilterChip(
            title: table.title,
            badge: counts[table].map { $0.formatted() },
            systemImage: included ? "checkmark" : "xmark",
            style: filter.isPassthrough ? .bypassed : (included ? .selected : .unselected)
        ) {
            filter.toggle(table)
        }
        .accessibilityValue([state, rows].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint(filter.isPassthrough ? "Turns Passthrough off and \(change.lowercasedFirst)." : "\(change).")
        .accessibilityAction(named: "Only \(table.title)") { filter.only(table) }
        .accessibilityAction(named: "Include every table") { filter.includeAll() }
        .contextMenu {
            Button("Only \(table.title)", systemImage: "scope") { filter.only(table) }
            Button("Include every table", systemImage: "checklist.checked") { filter.includeAll() }
        }
    }
}

private extension String {
    /// "Excludes Games" → "excludes Games".
    var lowercasedFirst: String {
        guard let first else { return self }
        return first.lowercased() + dropFirst()
    }
}

private struct FilterChip: View {
    enum Style {
        case selected
        case unselected
        /// Kept, but not applied: the passthrough is on.
        case bypassed
    }

    let title: String
    var badge: String?
    let systemImage: String
    let style: Style
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .imageScale(.small)
                Text(title)
                if let badge {
                    Text(badge)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(style == .selected ? Color.white.opacity(0.85) : .secondary)
                }
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(style == .selected ? Color.white : Color.primary)
            .background {
                Capsule()
                    .fill(style == .selected ? Color.accentColor : Color(.secondarySystemFill))
            }
            .overlay {
                if style == .bypassed {
                    Capsule()
                        .strokeBorder(Color.secondary, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
            }
            .opacity(style == .bypassed ? 0.55 : 1)
        }
        .buttonStyle(.plain)
        // The title alone: the state symbol would be read by its own name ("Close" for the
        // cross), and the callers put the state and the row count in the value.
        .accessibilityLabel(title)
    }
}

/// Lays its subviews out left to right, starting a new line when the next one does not fit, so
/// every chip of the filter stays in sight.
private struct FlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(of: subviews, width: proposal.width ?? .infinity)
        let width = lines.map(\.width).max() ?? 0
        let height = lines.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(lines.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in lines(of: subviews, width: bounds.width) {
            var x = bounds.minX
            for (index, size) in zip(line.indices, line.sizes) {
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (line.height - size.height) / 2),
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += line.height + lineSpacing
        }
    }

    private struct Line {
        var indices: [Int] = []
        var sizes: [CGSize] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func lines(of subviews: Subviews, width: CGFloat) -> [Line] {
        var lines: [Line] = []
        var line = Line()
        for index in subviews.indices {
            var size = subviews[index].sizeThatFits(.unspecified)
            if size.width > width {
                // Wider than a line: as wide as a line, taller instead.
                size = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil))
            }
            if !line.indices.isEmpty, line.width + spacing + size.width > width {
                lines.append(line)
                line = Line()
            }
            line.width += (line.indices.isEmpty ? 0 : spacing) + size.width
            line.height = max(line.height, size.height)
            line.indices.append(index)
            line.sizes.append(size)
        }
        if !line.indices.isEmpty {
            lines.append(line)
        }
        return lines
    }
}
