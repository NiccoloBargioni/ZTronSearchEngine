import SwiftUI

/// How wide an SF Symbol is where UIKit shows it as an image: its advance in a line of text.
///
/// A `Text` that holds one symbol is laid out as wide as the symbol's advance rounded up to a
/// device pixel, and the advance carries floating-point noise: 14.333334 pt at 3x is 43.000002
/// px, which rounds up to 44. UIKit's image of the same symbol is 43 px wide. Measured on
/// 17.5 at 3x for twelve symbols at the twelve content sizes in three weights: the lone text
/// is a pixel wider than UIKit's image in 154 of 432 and never narrower ("map" at the
/// extra-small and extra-large sizes, which put a token's label a pixel from the reference's
/// and made the token a pixel wider); the advance, read from several copies of the symbol in
/// one line, is UIKit's width in 432 of 432 (section 14.6 of the parity host's
/// MEASUREMENTS.md, cause 9).
enum ZTronSymbolAdvance {
    /// How many copies of the symbol the measured line holds. The line is at most a pixel
    /// wider than its advances, so a copy's share of that is an eighth of a pixel.
    static let copies = 8

    /// The advance of one symbol, from the laid-out width of a line of `copies` of it: on the
    /// device pixel nearest to its share. `nil` where nothing was measured.
    static func width(ofRun run: CGFloat, copies: Int, scale: CGFloat) -> CGFloat? {
        guard run > 0, copies > 0, scale > 0, run.isFinite else { return nil }
        let pixels = (run * scale / CGFloat(copies)).rounded()
        return pixels > 0 ? pixels / scale : nil
    }

    /// `copies` of `symbol` in one line.
    static func run(of symbol: Text) -> Text {
        (1..<copies).reduce(symbol) { line, _ in line + symbol }
    }
}

/// A symbol in a box as wide as its advance (`ZTronSymbolAdvance`). The first subview is the
/// symbol as it is drawn, which keeps its place and its baseline; the second is a line of
/// copies of it, never shown, whose width gives the advance. That line must not be of fixed
/// size: it is asked for its ideal width and then placed in none.
@available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
struct ZTronSymbolAdvanceLayout: Layout {
    var copies: Int
    var scale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let symbol = subviews.first else { return .zero }
        let drawn = symbol.sizeThatFits(.unspecified)
        guard subviews.count > 1,
              let advance = ZTronSymbolAdvance.width(ofRun: subviews[1].sizeThatFits(.unspecified).width, copies: copies, scale: scale),
              // The advance is the drawn width or a pixel less; anything else was not this symbol's.
              advance <= drawn.width + 0.001, drawn.width - advance <= 1 / scale + 0.001 else { return drawn }
        return CGSize(width: advance, height: drawn.height)
    }

    /// The symbol at the box's origin, at its own size. The line of copies is only measured:
    /// it is placed in no room, so that nothing of it, shown or not, reaches past the box (at
    /// AX5 eight copies are 432 pt wide). Laid at its own width over the field it cost
    /// `tap-select` its touch right of the tokens on the 17.5 iPhone 15 (section 14.6 of the
    /// parity host's MEASUREMENTS.md, cause 9).
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, subview) in subviews.enumerated() {
            subview.place(at: bounds.origin, anchor: .topLeading, proposal: index == 0 ? .unspecified : .zero)
        }
    }

    func explicitAlignment(
        of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGFloat? {
        guard let symbol = subviews.first else { return nil }
        return bounds.minY + symbol.dimensions(in: .unspecified)[guide]
    }
}
