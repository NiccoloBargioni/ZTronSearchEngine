import SwiftUI

/// How wide the field's row is while it scrolls to its end.
///
/// UIKit's field editor makes its content a whole number of points wide, rounded up, and
/// scrolls an overflowing row by that width less the text area's: the content keeps its
/// place in that width, so what is left of the last point stands between the content's end
/// and the area's edge. Measured on 17.5 (iPhone 15 at 3x; `cancel` and `token-overflow` at
/// the XS, L, XXXL and AX5 sizes, tokens alone and with text, both directions):
///
///     content 260.67 pt in a 237.67 pt area: 261 pt, scrolled by 23.33
///     content 981.33 pt in a 311 pt area:    982 pt, scrolled by 671
///     content 1893.13 pt in a 301.67 pt area: 1894 pt, scrolled by 1592.33
///
/// The content is everything from the first token's slot to the last one's, or to the end of
/// the text. The room the tables carry for it (`caretRoomAfterToken`, `caretRoomAfterText`)
/// was sampled with one content at each size, twelve tokens and an "x", and is this rule's
/// value for that content at every one of the sixty sampled entries (iOS 17 at 3x and 2x,
/// 18, 26 and 27, twelve sizes each; section 14.6 of the parity host's MEASUREMENTS.md,
/// cause 13). For any other content it is off by up to a point.
///
/// A row of tokens alone that ends on a whole point is a point wider in UIKit in some rows
/// at 3x: the width it rounds up is a sum in floating point, slot after slot, and a third
/// is not a binary fraction (`summedSlots`).
enum ZTronRowWidth {
    /// A thousandth of a point is layout's noise: 261.0000001 is 261.
    private static let noise: CGFloat = 0.001

    /// The width UIKit gives content `width` wide: the next whole point.
    static func wholePoints(_ width: CGFloat) -> CGFloat {
        (width - noise).rounded(.up)
    }

    /// The width of a row of tokens alone as UIKit's text layout adds it up: the slots in the
    /// order of the text, each the token's width, a whole number of pixels over the scale,
    /// and the spacing around it, in floating point.
    ///
    /// At 3x the sum of slots that end on a whole point comes out a few 10⁻¹³ pt above it, at
    /// it or below it, and UIKit rounds that up: 986.0000000000001 pt is 987. Measured on
    /// 17.5 and 18.6 (iPhone 15 at 3x; every run of five or more of the twelve tokens of
    /// `token-overflow` at L in both directions, and the twelve at M, XXL and AX1): this sum
    /// says which whole rows the editor made a point wider, in every one of them, and in the
    /// runs looked at once it was built (17.5 at M, XXL and AX4, and 27.0 at L; section 14.7
    /// of the parity host's MEASUREMENTS.md). At 2x and 1x the sum is exact.
    static func summedSlots(tokenPixels: [Int], scale: CGFloat, spacing: CGFloat) -> CGFloat {
        var width: CGFloat = 0
        for pixels in tokenPixels {
            width += CGFloat(pixels) / scale + spacing
        }
        return width
    }

    /// The width UIKit gives a row of tokens alone, `width` wide as the row's views add up
    /// and `summed` wide as UIKit adds its slots up: the next whole point, and one more where
    /// the width is a whole number that the sum lands above.
    static func wholePoints(_ width: CGFloat, summed: CGFloat?) -> CGFloat {
        let whole = wholePoints(width)
        guard let summed, abs(width - whole) <= noise, summed > whole else { return whole }
        return whole + 1
    }

    /// The room after the content, at the row's end.
    ///
    /// A row that scrolls to its end keeps what is left of its last whole point. A row that
    /// does not keeps `restingRoom`, the sampled room, which matters only where the row's end
    /// stands at an edge by alignment. A row within a point of the area's width scrolls as
    /// soon as its whole-point width passes the area's, as the rule says; no content that
    /// close to the width was measured.
    ///
    /// `summedSlots` is the width of a row of tokens alone as UIKit adds it up, where the row
    /// is one; a row with text has none.
    static func endRoom(
        contentWidth: CGFloat, areaWidth: CGFloat, scrollsToEnd: Bool, restingRoom: CGFloat, summedSlots: CGFloat? = nil
    ) -> CGFloat {
        guard scrollsToEnd, contentWidth > 0 else { return restingRoom }
        let whole = wholePoints(contentWidth, summed: summedSlots)
        guard whole > areaWidth + noise else { return restingRoom }
        return max(0, whole - contentWidth)
    }
}

/// The field's row: the tokens, then the input, from the row's start, their tops on one
/// line, nothing between them, as `HStack(alignment: .top, spacing: 0)` lays them out.
///
/// What it adds is the room after the content, which depends on the content's own width
/// (`ZTronRowWidth`) and so is known only when the row is laid out. The input, the last
/// view, takes that room, so the text field ends where the reference's editor does, and
/// takes what is left of the width it is offered where the field says so
/// (`inputTakesRemainingWidth`).
@available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
struct ZTronRowLayout: Layout {
    /// The text area's width.
    var areaWidth: CGFloat
    /// Whether a row wider than the area shows its end, where the caret is.
    var scrollsToEnd: Bool
    /// The room after the content of a row that does not scroll to its end.
    var restingRoom: CGFloat
    /// Whether the input takes the width the tokens leave.
    var inputTakesRemainingWidth: Bool
    /// For a row of tokens alone: what stands before the first token's chip in its view and
    /// before every other one's (the row's spacing, a slot's width less its token's), and
    /// the screen's scale. With them the layout adds the slots up as UIKit does
    /// (`ZTronRowWidth.summedSlots`). Nil for a row with text.
    var tokenMargins: (first: CGFloat, spacing: CGFloat, scale: CGFloat)?

    private struct Measure {
        var sizes: [CGSize]
        var tops: [CGFloat]
        var width: CGFloat
        var height: CGFloat
        var line: CGFloat
    }

    private func measure(_ proposal: ProposedViewSize, _ subviews: Subviews) -> Measure {
        guard let input = subviews.last else { return Measure(sizes: [], tops: [], width: 0, height: 0, line: 0) }
        let natural = ProposedViewSize(width: nil, height: proposal.height)
        var sizes = subviews.dropLast().map { $0.sizeThatFits(natural) }
        let tokensWidth = sizes.reduce(0) { $0 + $1.width }
        let inputWidth = input.sizeThatFits(natural).width
        var summed: CGFloat?
        if scrollsToEnd, let margins = tokenMargins, margins.scale > 0, !sizes.isEmpty {
            let pixels = sizes.enumerated().map { index, size in
                Int(((size.width - (index == 0 ? margins.first : margins.spacing)) * margins.scale).rounded())
            }
            summed = ZTronRowWidth.summedSlots(tokenPixels: pixels, scale: margins.scale, spacing: margins.spacing)
        }
        let room = ZTronRowWidth.endRoom(
            contentWidth: tokensWidth + inputWidth, areaWidth: areaWidth, scrollsToEnd: scrollsToEnd, restingRoom: restingRoom,
            summedSlots: summed
        )
        var offered = inputWidth + room
        if inputTakesRemainingWidth, let width = proposal.width, width.isFinite {
            offered = max(offered, width - tokensWidth)
        }
        let inputProposal = ProposedViewSize(width: offered, height: proposal.height)
        sizes.append(input.sizeThatFits(inputProposal))
        var tops: [CGFloat] = []
        for (index, subview) in subviews.enumerated() {
            let size = ProposedViewSize(width: sizes[index].width, height: proposal.height)
            tops.append(subview.dimensions(in: size)[VerticalAlignment.top])
        }
        // The tops stand on one line; a view whose top guide is below its edge rises above it.
        let line = tops.max() ?? 0
        let height = zip(sizes, tops).map { line - $1 + $0.height }.max() ?? 0
        return Measure(sizes: sizes, tops: tops, width: sizes.reduce(0) { $0 + $1.width }, height: height, line: line)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let measured = measure(proposal, subviews)
        return CGSize(width: measured.width, height: measured.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let measured = measure(ProposedViewSize(width: bounds.width, height: proposal.height), subviews)
        var x = bounds.minX
        for (index, subview) in subviews.enumerated() {
            let size = measured.sizes[index]
            subview.place(
                at: CGPoint(x: x, y: bounds.minY + measured.line - measured.tops[index]), anchor: .topLeading,
                proposal: ProposedViewSize(width: size.width, height: proposal.height)
            )
            x += size.width
        }
    }
}
