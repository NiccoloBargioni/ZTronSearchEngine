import SwiftUI

/// An SF Symbol drawn the way UIKit's image view draws it, as an alpha mask the size of its box.
///
/// Measured on iOS 18.6 by the parity host (`GlyphLab`, experiment B): the reference's glyph view
/// shows a bitmap as large as the symbol's ink rounded up to whole pixels, with the ink's
/// bottom-left corner on a pixel boundary (a y-up Core Graphics context), centred in the view
/// (whole pixels, rounded down). SwiftUI's own drawing of the same symbol at the same size puts
/// the outline a fraction of a pixel from there, which shows as up to ΔE 7 along its edges at
/// every content size but L, where both happen to fall on the same pixel phase.
///
/// The outline is drawn by Core Graphics through `ImageRenderer.render`, which hands it the
/// symbol's vector path: the same rasteriser as UIKit's, at the same phase. The ink is found at
/// 32 times the display scale and its bottom edge refined in a strip at 512 times. At 32 times
/// the whole symbol would be a bitmap some 5000 px square at AX5 (about 100 MB), so only a
/// render at 2 times and strips of the 32 times bitmap around that render's ink edges are drawn
/// (`inkBounds`), which find what a scan of the whole bitmap finds (`SymbolRasterTests`).
@available(iOS 16.0, macOS 13.0, *)
@MainActor
enum ZTronSymbolRaster {
    struct Key: Hashable {
        var name: String
        var pointSize: CGFloat
        var weight: Font.Weight
        var scale: Image.Scale
        var boxWidth: CGFloat
        var boxHeight: CGFloat
        var displayScale: CGFloat
        var layoutDirection: LayoutDirection
        var legibilityWeight: LegibilityWeight?
        /// The symbol's primary layer is erased from its secondary one, each drawn on its own
        /// (`xmark.circle.fill`: the X out of the disc). See `draw`.
        var erasesPrimaryLayer = false
    }

    private static var cache: [Key: CGImage] = [:]

    /// The mask (black ink, alpha = coverage) of `box` at `displayScale`, or `nil` when it cannot
    /// be drawn (then the caller draws the symbol itself).
    static func mask(for key: Key) -> CGImage? {
        if let cached = cache[key] { return cached }
        guard let image = draw(key) else { return nil }
        if cache.count > 64 { cache.removeAll() }
        cache[key] = image
        return image
    }

    /// A symbol with a layer cut out of another (`erasesPrimaryLayer`) is drawn as the system
    /// draws it on screen: the outer layer whole, then the inner one erased from it, each with
    /// its own antialiasing. `ImageRenderer` hands Core Graphics such a symbol as one outline
    /// instead, whose edge differs where the two layers' edges meet a pixel together: on the
    /// Mac the X's end caps of `xmark.circle.fill` by up to 55 of 255 against AppKit's drawing,
    /// 7 with the layers (`SymbolRasterTests`); in the parity host the same caps were what kept
    /// the outline from the reference's clear symbol (36 to 59 of 255 on iOS 18.6, section 12.2
    /// of its MEASUREMENTS.md). The layers come from the palette rendering mode, one drawn and
    /// the other clear.
    private static func draw(_ key: Key) -> CGImage? {
        let symbol = Image(systemName: key.name)
            .font(.system(size: key.pointSize, weight: key.weight))
            .imageScale(key.scale)
        let content: AnyView, erased: AnyView?
        if key.erasesPrimaryLayer {
            content = AnyView(
                symbol.symbolRenderingMode(.palette).foregroundStyle(Color.clear, Color.black)
                    .environment(\.layoutDirection, key.layoutDirection)
                    .environment(\.legibilityWeight, key.legibilityWeight)
            )
            erased = AnyView(
                symbol.symbolRenderingMode(.palette).foregroundStyle(Color.black, Color.clear)
                    .environment(\.layoutDirection, key.layoutDirection)
                    .environment(\.legibilityWeight, key.legibilityWeight)
            )
        } else {
            content = AnyView(
                symbol.foregroundColor(.black)
                    .environment(\.layoutDirection, key.layoutDirection)
                    .environment(\.legibilityWeight, key.legibilityWeight)
            )
            erased = nil
        }
        var natural = CGSize.zero
        ImageRenderer(content: content).render { size, _ in natural = size }
        guard natural.width > 0, natural.height > 0, key.displayScale > 0 else { return nil }

        // The ink, in the renderer's coordinates (points, y up).
        let fine = key.displayScale * 32, margin: CGFloat = 1
        let fineWidth = Int(((natural.width + 2 * margin) * fine).rounded(.up))
        let fineHeight = Int(((natural.height + 2 * margin) * fine).rounded(.up))
        guard let fineInk = inkBounds(content, width: fineWidth, height: fineHeight, scale: fine, margin: margin) else { return nil }
        let inkLeft = CGFloat(fineInk.left) / fine - margin
        let inkRight = CGFloat(fineInk.right + 1) / fine - margin
        let inkTop = CGFloat(fineHeight - fineInk.top) / fine - margin
        var inkBottom = CGFloat(fineHeight - fineInk.bottom - 1) / fine - margin
        // The bottom edge decides the vertical phase: measure it again in a strip at 16 times the
        // resolution, across the columns that reach the lowest row.
        let finer = fine * 16
        let stripLeft = CGFloat(fineInk.bottomLeft - 4) / fine - margin, stripRight = CGFloat(fineInk.bottomRight + 5) / fine - margin
        let stripLow = inkBottom - 2 / fine, stripHigh = inkBottom + 2 / fine
        let stripWidth = Int(((stripRight - stripLeft) * finer).rounded(.up)), stripHeight = Int(((stripHigh - stripLow) * finer).rounded(.up))
        if stripWidth > 0, stripWidth < 8192, stripHeight > 0,
           let strip = ink(content, width: stripWidth, height: stripHeight, scale: finer, origin: CGPoint(x: stripLeft, y: stripLow)) {
            inkBottom = stripLow + CGFloat(stripHeight - strip.bottom - 1) / finer
        }

        let scale = key.displayScale
        let rasterWidth = ((inkRight - inkLeft) * scale - 0.001).rounded(.up)
        let rasterHeight = ((inkTop - inkBottom) * scale - 0.001).rounded(.up)
        let boxWidth = (key.boxWidth * scale).rounded(), boxHeight = (key.boxHeight * scale).rounded()
        guard boxWidth >= 1, boxHeight >= 1 else { return nil }
        let placeX = ((boxWidth - rasterWidth) / 2).rounded(.down), placeY = ((boxHeight - rasterHeight) / 2).rounded(.down)
        let translation = CGPoint(x: placeX / scale - inkLeft, y: (boxHeight - placeY - rasterHeight) / scale - inkBottom)
        func drawn(_ layer: AnyView) -> CGContext? {
            guard let context = bitmap(width: Int(boxWidth), height: Int(boxHeight)) else { return nil }
            context.saveGState()
            ImageRenderer(content: layer).render { _, draw in
                context.scaleBy(x: scale, y: scale)
                context.translateBy(x: translation.x, y: translation.y)
                draw(context)
            }
            context.restoreGState()
            return context
        }
        guard let context = drawn(content) else { return nil }
        if let erased {
            // Pixel on pixel: what is left of the outer layer is what the inner one does not cover.
            guard let hole = drawn(erased)?.makeImage() else { return nil }
            context.setBlendMode(.destinationOut)
            context.interpolationQuality = .none
            context.draw(hole, in: CGRect(x: 0, y: 0, width: boxWidth, height: boxHeight))
        }
        return context.makeImage()
    }

    struct Ink: Equatable {
        var left: Int
        var right: Int
        var top: Int
        var bottom: Int
        /// The columns with ink in the bottom row.
        var bottomLeft: Int
        var bottomRight: Int
    }

    private static func bitmap(width: Int, height: Int) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Where the content's ink is in the bitmap of `width` by `height` drawn at `scale` with the
    /// renderer's point (−`margin`, −`margin`) at its bottom-left corner, rows from the top: what
    /// `ink` finds in that bitmap, without drawing all of it. A render at a sixteenth of the scale
    /// gives the ink's edges to within a coarse pixel; each edge is then found in a strip of the
    /// fine bitmap two coarse pixels either side of it (a coarse pixel whose coverage rounds to
    /// nothing can still hold fine pixels with ink), across all the coarse ink. The strips sit on
    /// the fine bitmap's own pixel grid, so their pixels are its pixels.
    static func inkBounds<Content: View>(_ content: Content, width: Int, height: Int, scale: CGFloat, margin: CGFloat) -> Ink? {
        let ratio = 16, pad = 2
        let coarseWidth = (width + ratio - 1) / ratio, coarseHeight = (height + ratio - 1) / ratio
        guard width > 0, height > 0,
              let coarse = ink(content, width: coarseWidth, height: coarseHeight, scale: scale / CGFloat(ratio), origin: CGPoint(x: -margin, y: -margin))
        else { return nil }
        // Fine pixel columns from the left and rows from the bottom (the renderer's y is up).
        let coarseLow = coarseHeight - 1 - coarse.bottom, coarseHigh = coarseHeight - 1 - coarse.top
        let left = max(0, (coarse.left - pad) * ratio), right = min(width, (coarse.right + 1 + pad) * ratio)
        let low = max(0, (coarseLow - pad) * ratio), high = min(height, (coarseHigh + 1 + pad) * ratio)
        guard left < right, low < high else { return nil }

        /// The ink of the fine bitmap's columns `x` and rows `y` (from the bottom), in its pixels.
        func strip(_ x: Range<Int>, _ y: Range<Int>) -> (ink: Ink, top: Int, bottom: Int)? {
            guard !x.isEmpty, !y.isEmpty else { return nil }
            let origin = CGPoint(x: -margin + CGFloat(x.lowerBound) / scale, y: -margin + CGFloat(y.lowerBound) / scale)
            guard let found = ink(content, width: x.count, height: y.count, scale: scale, origin: origin) else { return nil }
            // The strip's rows from its top, as the whole bitmap's rows from its top.
            let rowOffset = height - y.upperBound
            return (found, found.top + rowOffset, found.bottom + rowOffset)
        }
        guard let leftEdge = strip(left..<min(right, (coarse.left + 1 + pad) * ratio), low..<high),
              let rightEdge = strip(max(left, (coarse.right - pad) * ratio)..<right, low..<high),
              let lowEdge = strip(left..<right, low..<min(high, (coarseLow + 1 + pad) * ratio)),
              let highEdge = strip(left..<right, max(low, (coarseHigh - pad) * ratio)..<high)
        else { return nil }
        let rightStart = max(left, (coarse.right - pad) * ratio)
        return Ink(
            left: leftEdge.ink.left + left, right: rightEdge.ink.right + rightStart, top: highEdge.top, bottom: lowEdge.bottom,
            bottomLeft: lowEdge.ink.bottomLeft + left, bottomRight: lowEdge.ink.bottomRight + left
        )
    }

    /// Where the content's ink is in a bitmap of `width` by `height`, drawn at `scale` with the
    /// renderer's point `origin` at the bitmap's bottom-left corner. Rows count from the top.
    static func ink<Content: View>(_ content: Content, width: Int, height: Int, scale: CGFloat, origin: CGPoint) -> Ink? {
        guard let context = bitmap(width: width, height: height) else { return nil }
        ImageRenderer(content: content).render { _, draw in
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -origin.x, y: -origin.y)
            draw(context)
        }
        guard let data = context.data else { return nil }
        let bytes = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var found = Ink(left: width, right: -1, top: height, bottom: -1, bottomLeft: width, bottomRight: -1)
        for row in 0..<height {
            for column in 0..<width where bytes[(row * width + column) * 4 + 3] > 0 {
                found.left = min(found.left, column)
                found.right = max(found.right, column)
                found.top = min(found.top, row)
                if row > found.bottom {
                    found.bottom = row
                    found.bottomLeft = column
                }
                if row == found.bottom { found.bottomRight = column }
            }
        }
        guard found.right >= found.left, found.bottom >= found.top else { return nil }
        return found
    }
}
