#if canImport(AppKit)
import AppKit
#endif
import SwiftUI
import XCTest
@testable import ZTronSearchEngineUI

/// The search glyph drawn as UIKit rasterises it (`ZTronSymbolRaster`, experiment B, measured in
/// the parity host on iOS 18.6). The ink is found from a coarse render and strips of the fine
/// bitmap; these tests hold that to a scan of the whole fine bitmap, the rule as measured.
@MainActor
final class SymbolRasterTests: XCTestCase {
    func testTheStripsFindTheInkAScanOfTheWholeBitmapFinds() throws {
        guard #available(iOS 16.0, macOS 13.0, *) else { throw XCTSkip("ImageRenderer needs iOS 16 or macOS 13") }
        let cases: [(name: String, size: CGFloat, weight: Font.Weight, scale: Image.Scale, displayScale: CGFloat)] = [
            ("magnifyingglass", 14, .regular, .medium, 3), // XS
            ("magnifyingglass", 17, .regular, .medium, 3), // L
            ("magnifyingglass", 23, .regular, .medium, 3), // XXXL
            ("magnifyingglass", 17, .bold, .medium, 3), // a bold weight
            ("magnifyingglass", 17, .regular, .medium, 2), // a 2x screen
            ("magnifyingglass", 17, .medium, .large, 3),
            ("xmark.circle.fill", 17, .regular, .medium, 3),
            ("magnifyingglass", 53, .regular, .small, 3), // AX5 (18.6 draws it at the small scale): some 5000 px square
        ]
        for item in cases {
            // As `ZTronSymbolRaster` draws it.
            let content = Image(systemName: item.name)
                .font(.system(size: item.size, weight: item.weight))
                .imageScale(item.scale)
                .foregroundColor(.black)
                .environment(\.layoutDirection, .leftToRight)
                .environment(\.legibilityWeight, item.weight == .bold ? .bold : nil)
            var natural = CGSize.zero
            ImageRenderer(content: content).render { size, _ in natural = size }
            XCTAssertGreaterThan(natural.width, 0, item.name)
            let fine = item.displayScale * 32, margin: CGFloat = 1
            let width = Int(((natural.width + 2 * margin) * fine).rounded(.up))
            let height = Int(((natural.height + 2 * margin) * fine).rounded(.up))
            let whole = ZTronSymbolRaster.ink(content, width: width, height: height, scale: fine, origin: CGPoint(x: -margin, y: -margin))
            let strips = ZTronSymbolRaster.inkBounds(content, width: width, height: height, scale: fine, margin: margin)
            let label = "\(item.name) \(item.size) pt \(item.weight) \(item.scale) @\(item.displayScale)x"
            XCTAssertNotNil(whole, label)
            XCTAssertEqual(strips, whole, label)
        }
    }

    /// The mask holds the ink as UIKit's glyph view does: a bitmap as large as the ink rounded
    /// up to whole pixels, centred in the box with the remainder rounded down. On iOS the product
    /// as measured on 18.6 is pinned too (the bitmaps that matched the reference to ΔE 0.65).
    func testTheMaskPutsTheInkWhereUIKitDoes() throws {
        guard #available(iOS 16.0, macOS 13.0, *) else { throw XCTSkip("ImageRenderer needs iOS 16 or macOS 13") }
        // Content size, then the box and the ink (width, height, left, top) in pixels at 3x.
        let measured: [(ZTronSearchFieldMetrics.ContentSize, [Int])] = [
            (.xSmall, [51, 47, 41, 41, 5, 3]),
            (.xxxLarge, [82, 77, 66, 67, 8, 5]),
            (.accessibility5, [148, 144, 120, 122, 14, 11]),
        ]
        for (size, numbers) in measured {
            let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: 18, contentSize: size)
            let key = ZTronSymbolRaster.Key(
                name: "magnifyingglass", pointSize: metrics.fontSize, weight: metrics.fontWeight, scale: metrics.glyphScale.imageScale,
                boxWidth: metrics.glyphWidth, boxHeight: metrics.glyphHeight, displayScale: 3, layoutDirection: .leftToRight,
                legibilityWeight: nil
            )
            let mask = try XCTUnwrap(ZTronSymbolRaster.mask(for: key), "\(size)")
            let ink = try XCTUnwrap(Self.inkBounds(of: mask), "\(size)")
            XCTAssertEqual([mask.width, mask.height], Array(numbers[0...1]), "the box at 3x, \(size)")
            XCTAssertEqual(ink.minX, (mask.width - ink.width) / 2, "centred, rounded down, \(size)")
            XCTAssertEqual(ink.minY, (mask.height - ink.height) / 2, "centred, rounded down, \(size)")
            #if os(iOS)
            XCTAssertEqual([ink.width, ink.height, ink.minX, ink.minY], Array(numbers[2...5]), "18.6, \(size)")
            #endif
        }
    }

    /// The pixels of `image` whose alpha is not 0, rows from the top.
    private static func inkBounds(of image: CGImage) -> (minX: Int, minY: Int, width: Int, height: Int)? {
        let width = image.width, height = image.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        let bytes = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var left = width, right = -1, top = height, bottom = -1
        for row in 0..<height {
            for column in 0..<width where bytes[(row * width + column) * 4 + 3] > 0 {
                left = min(left, column); right = max(right, column); top = min(top, row); bottom = max(bottom, row)
            }
        }
        guard right >= left else { return nil }
        return (left, top, right - left + 1, bottom - top + 1)
    }

    func testTheMaskIsAsLargeAsItsBoxAndCached() throws {
        guard #available(iOS 16.0, macOS 13.0, *) else { throw XCTSkip("ImageRenderer needs iOS 16 or macOS 13") }
        let key = ZTronSymbolRaster.Key(
            name: "magnifyingglass", pointSize: 23, weight: .regular, scale: .medium, boxWidth: 31.67, boxHeight: 29.67,
            displayScale: 3, layoutDirection: .leftToRight, legibilityWeight: nil
        )
        let mask = try XCTUnwrap(ZTronSymbolRaster.mask(for: key))
        XCTAssertEqual(mask.width, Int((31.67 * 3).rounded()))
        XCTAssertEqual(mask.height, Int((29.67 * 3).rounded()))
        XCTAssertTrue(ZTronSymbolRaster.mask(for: key) === mask, "a second request is served from the cache")
    }

    /// The clear symbol's mask holds what is left of the disc where the X is not, and stays in
    /// its box like any other mask.
    func testTheClearSymbolsXIsErasedFromItsDisc() throws {
        guard #available(iOS 16.0, macOS 13.0, *) else { throw XCTSkip("ImageRenderer needs iOS 16 or macOS 13") }
        var key = ZTronSymbolRaster.Key(
            name: "xmark.circle.fill", pointSize: 23, weight: .regular, scale: .medium, boxWidth: 27, boxHeight: 27,
            displayScale: 2, layoutDirection: .leftToRight, legibilityWeight: nil, erasesPrimaryLayer: true
        )
        let layers = try XCTUnwrap(Self.alpha(of: try XCTUnwrap(ZTronSymbolRaster.mask(for: key))))
        key.erasesPrimaryLayer = false
        let outline = try XCTUnwrap(Self.alpha(of: try XCTUnwrap(ZTronSymbolRaster.mask(for: key))))
        XCTAssertEqual([layers.width, layers.height], [54, 54])
        XCTAssertEqual(layers.bytes.count, outline.bytes.count)
        // The X's middle is empty, the disc beside it is whole, in both.
        let middle = (layers.height / 2) * layers.width + layers.width / 2
        XCTAssertEqual(layers.bytes[middle], 0)
        XCTAssertEqual(outline.bytes[middle], 0)
        XCTAssertEqual(layers.bytes[(layers.height / 2) * layers.width + layers.width / 4 - 4], 255)
        // The two drawings are the same symbol: they differ at a few pixels, the X's end caps.
        let differing = zip(layers.bytes, outline.bytes).filter { abs(Int($0) - Int($1)) > 12 }.count
        XCTAssertLessThan(differing, 60)
    }

    #if canImport(AppKit)
    /// On the Mac AppKit draws a symbol as UIKit does on iOS (CoreUI). Its `xmark.circle.fill`
    /// is the two layers, not the one outline `ImageRenderer` gives Core Graphics: measured
    /// here at 23 pt on a 2x screen, where AppKit's symbol is as large as SwiftUI's (worst
    /// difference of the 2026-12-23 run on macOS 27: the layers 7 of 255, the outline 51).
    func testTheClearSymbolsLayersAreWhatAppKitDraws() throws {
        guard #available(macOS 13.0, *) else { throw XCTSkip("ImageRenderer needs macOS 13") }
        let pointSize: CGFloat = 23, scale: CGFloat = 2
        var key = ZTronSymbolRaster.Key(
            name: "xmark.circle.fill", pointSize: pointSize, weight: .regular, scale: .medium, boxWidth: 27, boxHeight: 27,
            displayScale: scale, layoutDirection: .leftToRight, legibilityWeight: nil, erasesPrimaryLayer: true
        )
        let layers = try XCTUnwrap(Self.ink(of: try XCTUnwrap(ZTronSymbolRaster.mask(for: key))))
        key.erasesPrimaryLayer = false
        let outline = try XCTUnwrap(Self.ink(of: try XCTUnwrap(ZTronSymbolRaster.mask(for: key))))
        let appKit = try XCTUnwrap(Self.appKitInk(name: "xmark.circle.fill", pointSize: pointSize, scale: scale))
        guard appKit.width == layers.width, appKit.height == layers.height, outline.width == layers.width, outline.height == layers.height else {
            throw XCTSkip("AppKit draws the symbol \(appKit.width) by \(appKit.height) px here, SwiftUI \(layers.width) by \(layers.height)")
        }
        func worst(_ a: [UInt8], _ b: [UInt8]) -> Int { zip(a, b).map { abs(Int($0) - Int($1)) }.max() ?? 0 }
        let layersWorst = worst(layers.bytes, appKit.bytes), outlineWorst = worst(outline.bytes, appKit.bytes)
        XCTAssertLessThanOrEqual(layersWorst, 12, "the layers against AppKit")
        XCTAssertGreaterThan(outlineWorst, layersWorst, "the outline is no nearer to AppKit than the layers")
    }

    /// The symbol as AppKit draws it at `scale`, its ink's left and bottom edges on pixel
    /// boundaries (found at 32 times the scale), cut to its ink: alpha, rows from the top.
    private static func appKitInk(name: String, pointSize: CGFloat, scale: CGFloat) -> (bytes: [UInt8], width: Int, height: Int)? {
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular, scale: .medium)
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return nil }
        func drawn(width: Int, height: Int, scale: CGFloat, origin: CGPoint) -> CGImage? {
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -origin.x, y: -origin.y)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            image.draw(in: NSRect(origin: .zero, size: image.size))
            NSGraphicsContext.restoreGraphicsState()
            return context.makeImage()
        }
        let fine = scale * 32, margin: CGFloat = 1
        let fineWidth = Int(((image.size.width + 2 * margin) * fine).rounded(.up)), fineHeight = Int(((image.size.height + 2 * margin) * fine).rounded(.up))
        guard let whole = drawn(width: fineWidth, height: fineHeight, scale: fine, origin: CGPoint(x: -margin, y: -margin)),
              let found = inkBounds(of: whole) else { return nil }
        let left = CGFloat(found.minX) / fine - margin, bottom = CGFloat(fineHeight - found.minY - found.height) / fine - margin
        let width = Int((CGFloat(found.width) / fine * scale - 0.001).rounded(.up)), height = Int((CGFloat(found.height) / fine * scale - 0.001).rounded(.up))
        guard let tight = drawn(width: width, height: height, scale: scale, origin: CGPoint(x: left, y: bottom)) else { return nil }
        return alpha(of: tight)
    }
    #endif

    /// The alpha of `image`, rows from the top.
    private static func alpha(of image: CGImage) -> (bytes: [UInt8], width: Int, height: Int)? {
        let width = image.width, height = image.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        let bytes = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        return ((0..<(width * height)).map { bytes[$0 * 4 + 3] }, width, height)
    }

    /// The alpha of `image` cut to its ink, rows from the top.
    private static func ink(of image: CGImage) -> (bytes: [UInt8], width: Int, height: Int)? {
        guard let all = alpha(of: image), let bounds = inkBounds(of: image) else { return nil }
        var bytes: [UInt8] = []
        for row in bounds.minY..<(bounds.minY + bounds.height) {
            bytes.append(contentsOf: all.bytes[(row * all.width + bounds.minX)..<(row * all.width + bounds.minX + bounds.width)])
        }
        return (bytes, bounds.width, bounds.height)
    }
}
