import SwiftUI
import XCTest
import ZTronSearchFixtures
@testable import ZTronSearchEngineUI

/// The vibrancy fitted over light Liquid Glass (experiment C, measured in the parity host on
/// iOS 27.0, iPhone 15, light, L, left to right) is drawn only for a record that carries the
/// flag (27, and the versions 27 stands in for) and only in light, standard contrast, with
/// transparency on; content size, direction, scale and Bold Text do not gate it. The Cancel
/// xmark's offset is sampled apart and held to the geometry it was measured in.
@MainActor
final class GlassVibrancyTests: XCTestCase {
    typealias Field = ZTronSearchField<CatalogSchema>

    func testOnlyTheMajorWhoseGlassWasFittedCarriesTheFlag() {
        for (major, fitted) in [(16, false), (17, false), (18, false), (26, false), (27, true), (28, true)] {
            XCTAssertEqual(ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: .large).lightGlassVibrancy, fitted, "iOS \(major)")
        }
    }

    func testTheVibrancyIsDrawnInTheMeasuredAppearanceOnly() {
        let m27 = ZTronSearchFieldMetrics.metrics(forMajorVersion: 27, contentSize: .large)
        let m26 = ZTronSearchFieldMetrics.metrics(forMajorVersion: 26, contentSize: .large)
        let m18 = ZTronSearchFieldMetrics.metrics(forMajorVersion: 18, contentSize: .large)
        func draws(
            _ metrics: ZTronSearchFieldMetrics, native: Bool = true, scheme: ColorScheme = .light, contrast: ColorSchemeContrast = .standard,
            reduce: Bool = false
        ) -> Bool {
            Field.drawsLightGlassVibrancy(metrics, isNative: native, colorScheme: scheme, contrast: contrast, reduceTransparency: reduce)
        }
        XCTAssertTrue(draws(m27))
        XCTAssertFalse(draws(m26), "26 was not measured")
        XCTAssertFalse(draws(m18), "no glass")
        XCTAssertFalse(draws(m27, native: false), "the plain style keeps its colors")
        XCTAssertFalse(draws(m27, scheme: .dark))
        XCTAssertFalse(draws(m27, contrast: .increased))
        XCTAssertFalse(draws(m27, reduce: true), "no glass under Reduce Transparency")
    }

    func testTheCancelXmarkMovesOnlyWhereItsPlaceWasMeasured() {
        let m27 = ZTronSearchFieldMetrics.metrics(forMajorVersion: 27, contentSize: .large)
        let m26 = ZTronSearchFieldMetrics.metrics(forMajorVersion: 26, contentSize: .large)
        func offset(
            _ metrics: ZTronSearchFieldMetrics, direction: LayoutDirection = .leftToRight, size: DynamicTypeSize = .large, bold: Bool = false,
            scale: CGFloat = 3
        ) -> CGFloat {
            Field.cancelSymbolOffset(metrics, layoutDirection: direction, contentSize: size, boldText: bold, displayScale: scale)
        }
        XCTAssertEqual(offset(m27), -1.0 / 3, accuracy: 1e-9, "x 10.33 in the 44 pt circle, where the middle is 10.67")
        XCTAssertEqual(m27.cancelSymbolOffset, -1.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(offset(m26), 0, "not measured on 26")
        var titled = ZTronSearchFieldMetrics.metrics(forMajorVersion: 18, contentSize: .large)
        titled.cancelSymbolOffset = -1.0 / 3
        XCTAssertEqual(offset(titled), 0, "a title Cancel button has no xmark")
        XCTAssertEqual(offset(m27, direction: .rightToLeft), 0)
        XCTAssertEqual(offset(m27, size: .xxxLarge), 0)
        XCTAssertEqual(offset(m27, bold: true), 0)
        XCTAssertEqual(offset(m27, scale: 2), 0)
    }
}
