import SwiftUI
import XCTest
import ZTronSearchFixtures
@testable import ZTronSearchEngineUI

/// The 2x screen (the iPad (10th generation), section 13.2 of the parity host's
/// MEASUREMENTS.md): where UIKit puts on the pixel grid what was sampled at 3x, and that the
/// rules leave 3x as sampled.
final class TwoTimesScreenTests: XCTestCase {
    typealias Field = ZTronSearchField<CatalogSchema>

    /// SF's ascender and line (ascender plus descender) in units of its 2048 per em, as CoreText
    /// gives them on iOS 17 and 18: fixed here, because the test may run where the system font
    /// is another.
    private func baseline(_ metrics: ZTronSearchFieldMetrics, scale: CGFloat, ascenderGrowth: CGFloat = 0, lineGrowth: CGFloat = 0) -> CGFloat {
        Field.fontLineBaseline(
            fieldHeight: metrics.fieldHeight, ascender: metrics.fontSize * 1950 / 2048 + ascenderGrowth,
            lineHeight: metrics.fontSize * 2444 / 2048 + lineGrowth, scale: scale
        )
    }

    /// The line-origin rule gives every sampled baseline of 17 and 18 at 3x, so turning it on
    /// changes nothing on a 3x screen.
    func testTheLineOriginRuleGivesTheSampledBaselinesAtThreeTimes() {
        for major in [17, 18] {
            for size in ZTronSearchFieldMetrics.ContentSize.allCases {
                let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: size)
                XCTAssertTrue(metrics.textBaselineFromFontLine, "iOS \(major)")
                XCTAssertEqual(baseline(metrics, scale: 3), metrics.baseline, accuracy: 0.01, "iOS \(major) \(size)")
            }
        }
        for major in [26, 27] {
            XCTAssertFalse(ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: .large).textBaselineFromFontLine, "iOS \(major)")
        }
    }

    /// At 2x the large size's baseline is 24.0 pt, measured on the 17.5 and 18.6 iPad (the
    /// placeholder's ink a pixel higher than the clone's at the sampled 24.33, drawn at 24.5).
    /// Under Arabic (line 22.29 pt, ascender 16.89 at the large size, UIKit's body style on
    /// 17.5) it is 24.0 as well.
    func testTheLineOriginRuleAtTwoTimes() {
        for major in [17, 18] {
            let large = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: .large)
            XCTAssertEqual(baseline(large, scale: 2), 24.0, accuracy: 0.001, "iOS \(major)")
            XCTAssertEqual(baseline(large, scale: 2, ascenderGrowth: 16.8946 - 16.1865, lineGrowth: 2.0), 24.0, accuracy: 0.001, "iOS \(major) Arabic")
            XCTAssertEqual(baseline(large, scale: 3, ascenderGrowth: 16.8946 - 16.1865, lineGrowth: 2.0), 24.0, accuracy: 0.001, "iOS \(major) Arabic at 3x")
        }
    }

    /// Under a language with a taller line the text stands on the body style's own line, which
    /// CoreText gives as UIKit has it; the probes' line, known to a pixel, only says whether
    /// that is the line laid out. Figures of the 17.5 iPad at 2x, large size: SF 16.1865 and
    /// 20.2871 pt, the Arabic body style 16.8946 and 22.2871, the probes' growth 1.0 and 2.0.
    func testTheLanguagesLineIsTheStylesWhereTheProbesAgree() {
        let system = (ascender: CGFloat(16.1865), height: CGFloat(20.2871))
        let arabic = (ascender: CGFloat(16.8946), height: CGFloat(22.2871))
        let probes = ZTronLineProbe(height: 2.0, baseline: 1.0)

        // No taller line laid out (English): the system font's line, whatever the style's is.
        var line = Field.languageLine(style: arabic, system: system, growth: ZTronLineProbe(), scale: 2)
        XCTAssertEqual(line.ascender, system.ascender)
        XCTAssertEqual(line.height, system.height)

        line = Field.languageLine(style: arabic, system: system, growth: probes, scale: 2)
        XCTAssertEqual(line.ascender, arabic.ascender)
        XCTAssertEqual(line.height, arabic.height)

        // A style line that is not the one laid out (a system that does not read the
        // descriptor), or none: the probes' line.
        for style in [system, nil] {
            line = Field.languageLine(style: style, system: system, growth: probes, scale: 2)
            XCTAssertEqual(line.ascender, 17.1865, accuracy: 0.0001)
            XCTAssertEqual(line.height, 22.2871, accuracy: 0.0001)
        }
        line = Field.languageLine(style: (ascender: 16.8946, height: 23.0), system: system, growth: probes, scale: 2)
        XCTAssertEqual(line.height, 22.2871, accuracy: 0.0001, "more than a pixel taller than the probes' line")
        XCTAssertNil(Field.laidOutStyleLine(style: arabic, system: system, growth: ZTronLineProbe(), scale: 2))
        XCTAssertNil(Field.laidOutStyleLine(style: system, system: system, growth: probes, scale: 2))
        XCTAssertEqual(Field.laidOutStyleLine(style: arabic, system: system, growth: probes, scale: 3)?.ascender, arabic.ascender)
    }

    /// The baseline under Arabic at 2x, on UIKit's body line of 17.5 (ascender and line per
    /// content size, a probe binary on the simulator): 20.5 pt at the extra-small size, where
    /// the probes' line put it at 20.0 and the reference's text stood a pixel lower (rows 21
    /// to 40 against 20 to 39, the 17.5 iPad); 24.0 at the large size as before.
    func testTheArabicBaselineAtTwoTimes() {
        func arabicBaseline(_ size: ZTronSearchFieldMetrics.ContentSize, ascender: CGFloat, line: CGFloat) -> CGFloat {
            let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: 17, contentSize: size, displayScale: 2)
            return Field.fontLineBaseline(fieldHeight: metrics.fieldHeight, ascender: ascender, lineHeight: line, scale: 2)
        }
        XCTAssertEqual(arabicBaseline(.xSmall, ascender: 13.9740, line: 18.4343), 20.5, accuracy: 0.001)
        XCTAssertEqual(arabicBaseline(.large, ascender: 16.8946, line: 22.2871), 24.0, accuracy: 0.001)
        XCTAssertEqual(arabicBaseline(.xxxLarge, ascender: 22.8046, line: 30.0836), 31.5, accuracy: 0.001)
        XCTAssertEqual(arabicBaseline(.accessibility5, ascender: 52.2173, line: 68.8844), 68.5, accuracy: 0.001)
    }

    /// UIKit's body line under Arabic on 17.5 at the twelve content sizes, ascender and line
    /// (`UIFont.preferredFont(forTextStyle: .body)`, read in a probe binary on the simulator).
    private static let arabicLines: [(ascender: CGFloat, line: CGFloat)] = [
        (13.9740, 18.434303977272727), (14.9475, 19.718572443181817), (15.9210, 21.002840909090907),
        (16.8946, 22.287109374999993), (18.8416, 24.85564630681818), (20.7887, 27.424183238636363),
        (22.8046, 30.083629261363633), (27.6723, 36.504971590909086), (32.6088, 43.01722301136364),
        (39.4925, 52.09801136363635), (46.3761, 61.178799715909086), (52.2173, 68.88441051136363),
    ]

    /// The placeholder is a label, placed by another rule than the typed text's line: under
    /// Arabic at 3x UIKit's label stands at these pixels at the twelve content sizes and its
    /// text on these baselines (17.5, a `UISearchBar` in a probe binary on the iPhone 15
    /// simulator; AX5's baseline from the matrix). The text's rule gives a pixel more at the
    /// extra-small, XXL and AX5 sizes, where the clone's placeholder stood a pixel low.
    func testThePlaceholdersLabelUnderArabicAtThreeTimes() {
        let origins: [CGFloat] = [18, 19, 20, 21, 22, 22, 26, 29, 33, 40, 46, 48]
        let baselines: [CGFloat?] = [60, 64, 68, 72, 79, 84, 94, 112, 131, 158, nil, 205]
        var apart: [ZTronSearchFieldMetrics.ContentSize] = []
        for (index, size) in ZTronSearchFieldMetrics.ContentSize.allCases.enumerated() {
            let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: 17, contentSize: size, displayScale: 3)
            let arabic = Self.arabicLines[index]
            let origin = Field.placeholderLabelOrigin(fieldHeight: metrics.fieldHeight, lineHeight: arabic.line, scale: 3)
            XCTAssertEqual(origin * 3, origins[index], accuracy: 0.001, "\(size)")
            let placeholder = Field.placeholderLabelBaseline(
                fieldHeight: metrics.fieldHeight, ascender: arabic.ascender, lineHeight: arabic.line, scale: 3
            )
            if let baseline = baselines[index] {
                XCTAssertEqual(placeholder * 3, baseline, accuracy: 0.001, "\(size)")
            }
            let text = Field.fontLineBaseline(fieldHeight: metrics.fieldHeight, ascender: arabic.ascender, lineHeight: arabic.line, scale: 3)
            if abs(text - placeholder) > 0.001 {
                XCTAssertEqual((text - placeholder) * 3, 1, accuracy: 0.001, "\(size)")
                apart.append(size)
            }
        }
        XCTAssertEqual(apart, [.xSmall, .xxLarge, .accessibility5])
    }

    /// At 2x under Arabic the label's rule and the text's give one baseline at every size:
    /// UIKit's (17.5, the same probe on the iPad (10th generation) simulator).
    func testThePlaceholdersLabelUnderArabicAtTwoTimes() {
        let origins: [CGFloat] = [13, 13, 13, 14, 15, 15, 17, 19, 22, 26, 30, 33]
        let baselines: [CGFloat] = [41, 43, 45, 48, 53, 57, 63, 74, 87, 105, 123, 137]
        for (index, size) in ZTronSearchFieldMetrics.ContentSize.allCases.enumerated() {
            let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: 17, contentSize: size, displayScale: 2)
            let arabic = Self.arabicLines[index]
            XCTAssertEqual(
                Field.placeholderLabelOrigin(fieldHeight: metrics.fieldHeight, lineHeight: arabic.line, scale: 2) * 2, origins[index],
                accuracy: 0.001, "\(size)"
            )
            let placeholder = Field.placeholderLabelBaseline(
                fieldHeight: metrics.fieldHeight, ascender: arabic.ascender, lineHeight: arabic.line, scale: 2
            )
            XCTAssertEqual(placeholder * 2, baselines[index], accuracy: 0.001, "\(size)")
            XCTAssertEqual(
                Field.fontLineBaseline(fieldHeight: metrics.fieldHeight, ascender: arabic.ascender, lineHeight: arabic.line, scale: 2),
                placeholder, accuracy: 0.001, "\(size)"
            )
        }
    }

    /// On the system font's line the label's rule gives the sampled baseline at every content
    /// size, as the text's does: of 17 and 18 at 3x and of 17 at 2x. An English placeholder
    /// stays where it was.
    func testThePlaceholdersLabelOnTheSystemLine() {
        for (major, scale) in [(17, CGFloat(3)), (18, 3), (17, 2)] {
            for size in ZTronSearchFieldMetrics.ContentSize.allCases {
                let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: size, displayScale: scale)
                let placeholder = Field.placeholderLabelBaseline(
                    fieldHeight: metrics.fieldHeight, ascender: metrics.fontSize * 1950 / 2048,
                    lineHeight: metrics.fontSize * 2444 / 2048, scale: scale
                )
                XCTAssertEqual(placeholder, metrics.baseline, accuracy: 0.01, "iOS \(major) at \(scale)x, \(size)")
                XCTAssertEqual(placeholder, baseline(metrics, scale: scale), accuracy: 0.001, "iOS \(major) at \(scale)x, \(size)")
            }
        }
    }

    /// Where the label and the text rectangle differ by an odd number of pixels the half is
    /// settled as UIKit's own arithmetic settles it (a sweep of the field's height on 17.5):
    /// down while the label is taller than the rectangle, since a negative offset rounds away
    /// from zero, and at 3x, where a third is no binary fraction, by the last bit of the sum.
    func testThePlaceholdersLabelSettlesAHalfPixelAsUIKitDoes() {
        func origin(field pixels: CGFloat, line: CGFloat, scale: CGFloat) -> CGFloat {
            Field.placeholderLabelOrigin(fieldHeight: pixels / scale, lineHeight: line, scale: scale) * scale
        }
        // The AX5 Arabic line, a label of 207 px at 3x, in fields of 210, 216, 222 and 228 px:
        // halves of 1.5, 4.5, 7.5 and 10.5 px, every operand exact.
        let ax5 = Self.arabicLines[11].line
        for (field, label) in [(210, 1), (216, 4), (222, 8), (228, 11)] as [(CGFloat, CGFloat)] {
            XCTAssertEqual(origin(field: field, line: ax5, scale: 3), label, accuracy: 0.001, "a field of \(field) px")
        }
        // The extra-small line (56 px), the XL line (75 px) and the XXXL line (91 px) at 3x.
        XCTAssertEqual(origin(field: 93, line: Self.arabicLines[0].line, scale: 3), 18, accuracy: 0.001)
        XCTAssertEqual(origin(field: 97, line: Self.arabicLines[0].line, scale: 3), 20, accuracy: 0.001)
        XCTAssertEqual(origin(field: 101, line: Self.arabicLines[0].line, scale: 3), 23, accuracy: 0.001)
        XCTAssertEqual(origin(field: 196, line: Self.arabicLines[4].line, scale: 3), 61, accuracy: 0.001)
        XCTAssertEqual(origin(field: 98, line: Self.arabicLines[6].line, scale: 3), 4, accuracy: 0.001)
        XCTAssertEqual(origin(field: 100, line: Self.arabicLines[6].line, scale: 3), 4, accuracy: 0.001)
        // SF's extra-small line at 2x (a label of 34 px): down up to a field of 41 px, where the
        // rectangle is still shorter than the label, up from 43.
        let system: CGFloat = 16.70703125
        for (field, label) in [(35, 0), (37, 1), (39, 2), (41, 3), (43, 5), (45, 6)] as [(CGFloat, CGFloat)] {
            XCTAssertEqual(origin(field: field, line: system, scale: 2), label, accuracy: 0.001, "a field of \(field) px at 2x")
        }
    }

    /// A button's title line starts at its box's left edge under both layout directions, as
    /// UIKit's does (section 14.6 of the parity host's MEASUREMENTS.md): under a right-to-left
    /// layout that is the trailing edge, for the line in the text and for the text in the box.
    func testAButtonsTitleLineStartsAtItsBoxsLeftEdge() {
        let rightToLeft = Field.titleLineEdge(.rightToLeft)
        XCTAssertEqual(rightToLeft.text, .trailing)
        XCTAssertEqual(rightToLeft.frame, .trailing)
        let leftToRight = Field.titleLineEdge(.leftToRight)
        XCTAssertEqual(leftToRight.text, .leading)
        XCTAssertEqual(leftToRight.frame, .leading)
    }

    /// A token's label is tightened before it is cut, as the reference's is.
    func testATokensLabelTightensBeforeItIsCut() {
        XCTAssertTrue(Field.tokenLabelTightens)
    }

    /// The body style's line comes from a descriptor that names the content size by its place
    /// among the twelve.
    func testTheContentSizesPlaces() {
        XCTAssertEqual(ZTronSearchFieldMetrics.ContentSize.xSmall.place, 0)
        XCTAssertEqual(ZTronSearchFieldMetrics.ContentSize.large.place, 3)
        XCTAssertEqual(ZTronSearchFieldMetrics.ContentSize.xxxLarge.place, 6)
        XCTAssertEqual(ZTronSearchFieldMetrics.ContentSize.accessibility5.place, 11)
        XCTAssertNil(ZTronTextAdvance.bodyStyleLine(size: 0, contentSizePlace: 3))
        if let line = ZTronTextAdvance.bodyStyleLine(size: 17, contentSizePlace: 3) {
            XCTAssertGreaterThan(line.ascender, 0)
            XCTAssertGreaterThan(line.height, line.ascender)
        }
    }

    /// The row floors to whole pixels under right to left on 17 and 18, its content against the
    /// right edge: at 2x the first token laid out at 700.33 pt moves to 700.0 (⅓ pt left); a
    /// place on the grid stays, and so does a row a deletion moved against the left edge.
    func testARightToLeftRowStandsOnThePixelAtOrLeftOfItsPlace() {
        for major in [17, 18] {
            let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: .large)
            XCTAssertTrue(metrics.rightToLeftRowFloorsToPixels, "iOS \(major)")
            func offset(_ x: CGFloat?, scale: CGFloat, interface: LayoutDirection = .rightToLeft,
                        edge: ZTronSearchFieldEdge = .right, tokens: Bool = true) -> CGFloat {
                Field.rowPixelOffset(metrics, interface: interface, contentEdge: edge, hasTokens: tokens, firstTokenX: x, scale: scale)
            }
            XCTAssertEqual(offset(700 + 1.0 / 3, scale: 2), 1.0 / 3, accuracy: 0.0001, "iOS \(major)")
            XCTAssertEqual(offset(700.3333333333334, scale: 2), 1.0 / 3, accuracy: 0.0001, "iOS \(major): sampler noise")
            XCTAssertEqual(offset(700.5, scale: 2), 0, "iOS \(major): on the grid")
            XCTAssertEqual(offset(700.4999999, scale: 2), 0, "iOS \(major): within noise of the grid")
            XCTAssertEqual(offset(273.0, scale: 3), 0, "iOS \(major): 3x")
            XCTAssertEqual(offset(272 + 2.0 / 3, scale: 3), 0, "iOS \(major): a third is a pixel at 3x")
            XCTAssertEqual(offset(700 + 1.0 / 3, scale: 2, interface: .leftToRight, edge: .left), 0, "iOS \(major): left to right")
            XCTAssertEqual(offset(34 + 1.0 / 3, scale: 2, edge: .left), 0, "iOS \(major): moved against the left edge")
            XCTAssertEqual(offset(700 + 1.0 / 3, scale: 2, tokens: false), 0, "iOS \(major): no tokens")
            XCTAssertEqual(offset(nil, scale: 2), 0, "iOS \(major): not yet laid out")
        }
        for major in [26, 27] {
            let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: .large)
            XCTAssertFalse(metrics.rightToLeftRowFloorsToPixels, "iOS \(major)")
            XCTAssertEqual(
                Field.rowPixelOffset(metrics, interface: .rightToLeft, contentEdge: .right, hasTokens: true, firstTokenX: 700 + 1.0 / 3, scale: 2), 0,
                "iOS \(major)"
            )
        }
    }

    /// SF's line at `size`, as CoreText gives it on iOS 17 and later.
    private func line(_ size: CGFloat) -> (ascender: CGFloat, height: CGFloat) {
        (size * 1950 / 2048, size * 2444 / 2048)
    }

    private func tokenPlace(
        _ metrics: ZTronSearchFieldMetrics, scale: CGFloat, growth: ZTronLineProbe = ZTronLineProbe()
    ) -> ZTronTokenPlace {
        Field.tokenPlace(
            metrics, line: line(metrics.fontSize), growth: growth, labelHeight: nil, labelRise: growth.baseline, scale: scale
        )
    }

    /// UIKit's rule for a token's place gives every sampled token top and height: the four
    /// sampled majors at the twelve content sizes, all sampled at 3x. Five of the twelve tops
    /// are off the pixel grid there (XL and AX2 to AX5), and the rule gives those as well.
    func testTheTokenRuleGivesTheSampledTokensAtThreeTimes() {
        for major in ZTronSearchFieldMetrics.sampledMajorVersions {
            var offTheGrid = 0
            for size in ZTronSearchFieldMetrics.ContentSize.allCases {
                let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: size)
                let place = tokenPlace(metrics, scale: 3)
                XCTAssertEqual(place.top, metrics.tokenTop, accuracy: 0.001, "iOS \(major) \(size)")
                XCTAssertEqual(place.height, metrics.tokenHeight, accuracy: 0.001, "iOS \(major) \(size)")
                XCTAssertEqual(place.labelOffset, 0, accuracy: 0.0001, "iOS \(major) \(size)")
                XCTAssertEqual(place.pixelTop + place.fraction, place.top, accuracy: 0.004, "iOS \(major) \(size)")
                XCTAssertLessThanOrEqual(abs(place.fraction) * 3, 0.5, "iOS \(major) \(size)")
                if place.fraction != 0 { offTheGrid += 1 }
            }
            XCTAssertEqual(offTheGrid, 5, "iOS \(major)")
        }
    }

    /// At 2x the large size's token stands at 5.6865 pt and is 24.5 pt tall on 17 and 18
    /// (measured on the 17.5 iPad: the token's view at y 5.6865, its label at 7.6865), and at
    /// 9.69 on 27 (measured 9.69 to 34.0). It is laid out on the pixel above, 5.5 pt, and drawn
    /// 0.373 px below it.
    func testTheTokenRuleAtTwoTimes() {
        for major in [17, 18] {
            let place = tokenPlace(ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: .large), scale: 2)
            XCTAssertEqual(place.top, 5.6865, accuracy: 0.0001, "iOS \(major)")
            XCTAssertEqual(place.height, 24.5, accuracy: 0.0001, "iOS \(major)")
            XCTAssertEqual(place.pixelTop, 5.5, accuracy: 0.0001, "iOS \(major)")
            XCTAssertEqual(place.fraction * 2, 0.373, accuracy: 0.0002, "iOS \(major)")
            // The extra-small size's token is on the grid there (measured 5.0).
            let small = tokenPlace(ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: .xSmall), scale: 2)
            XCTAssertEqual(small.top, 5.0, accuracy: 0.0001, "iOS \(major)")
            XCTAssertEqual(small.fraction, 0, "iOS \(major)")
        }
        for major in [26, 27] {
            let place = tokenPlace(ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: .large), scale: 2)
            XCTAssertEqual(place.top, 9.6865, accuracy: 0.0001, "iOS \(major)")
            XCTAssertEqual(place.top + place.height, 34.1865, accuracy: 0.0001, "iOS \(major)")
        }
    }

    /// Under Arabic the body style's line is 2 pt taller and its ascender 0.71 pt higher at
    /// the large size: the token is 26.33 pt tall from 5.0 at 3x (C1-s04-ui-09) and 26.5 from
    /// 5.0 at 2x, at the line's origin and on the grid at both, and its label, drawn on the
    /// system font's own line, stands 0.29 pt above the token's middle.
    func testTheTokenRuleOnATallerLine() {
        let growth = ZTronLineProbe(height: 2.0, baseline: 16.8946 - 16.1865)
        for major in [17, 18] {
            let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: .large)
            let three = tokenPlace(metrics, scale: 3, growth: growth)
            XCTAssertEqual(three.top, 5.0, accuracy: 0.0001, "iOS \(major)")
            XCTAssertEqual(three.height, 26.0 + 1.0 / 3, accuracy: 0.0001, "iOS \(major)")
            XCTAssertEqual(three.fraction, 0, "iOS \(major)")
            XCTAssertEqual(three.labelOffset, 0.7081 - 1.0, accuracy: 0.0001, "iOS \(major)")
            let two = tokenPlace(metrics, scale: 2, growth: growth)
            XCTAssertEqual(two.top, 5.0, accuracy: 0.0001, "iOS \(major)")
            XCTAssertEqual(two.height, 26.5, accuracy: 0.0001, "iOS \(major)")
            XCTAssertEqual(two.fraction, 0, "iOS \(major)")
            // What the field's probes read at 2x: the baseline a whole point lower, where
            // UIKit's is 0.71. The token stands at the line's origin all the same.
            let probed = tokenPlace(metrics, scale: 2, growth: ZTronLineProbe(height: 2.0, baseline: 1.0))
            XCTAssertEqual(probed.top, 5.0, accuracy: 0.0001, "iOS \(major)")
            XCTAssertEqual(probed.fraction, 0, "iOS \(major)")
            XCTAssertEqual(probed.labelOffset, 0, accuracy: 0.0001, "iOS \(major)")
        }
    }

    /// On the style's own line (UIKit's Arabic body line of 17.5: ascender and line per content
    /// size) the token follows the rule where the line's baseline does not round up to a
    /// pixel: 0.2 pt above the line's origin at XXXL at 3x, as measured in UIKit, and 0.28 pt
    /// above it at AX5 at 2x. Elsewhere it stands at the origin, as it did on the probes' line.
    func testTheTokenRuleOnTheStylesLine() {
        func labelTop(_ size: ZTronSearchFieldMetrics.ContentSize, scale: CGFloat, ascender: CGFloat, height: CGFloat) -> CGFloat {
            let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: 17, contentSize: size, displayScale: scale)
            let system = line(metrics.fontSize)
            let growth = ZTronLineProbe(height: height - system.height, baseline: ascender - system.ascender)
            let place = Field.tokenPlace(
                metrics, line: system, growth: growth, labelHeight: nil, labelRise: growth.baseline, scale: scale,
                styleLine: (ascender, height)
            )
            return place.top + metrics.tokenLabelTop
        }
        XCTAssertEqual(labelTop(.large, scale: 2, ascender: 16.8946, height: 22.2871), 7.0, accuracy: 0.0001)
        XCTAssertEqual(labelTop(.large, scale: 3, ascender: 16.8946, height: 22.2871), 7.0, accuracy: 0.0001)
        XCTAssertEqual(labelTop(.xSmall, scale: 2, ascender: 13.9740, height: 18.4343), 6.5, accuracy: 0.0001)
        XCTAssertEqual(labelTop(.xxxLarge, scale: 2, ascender: 22.8046, height: 30.0836), 8.5, accuracy: 0.0001)
        XCTAssertEqual(labelTop(.xxxLarge, scale: 3, ascender: 22.8046, height: 30.0836), 8.6667 - 0.1954, accuracy: 0.001)
        XCTAssertEqual(labelTop(.accessibility5, scale: 2, ascender: 52.2173, height: 68.8844), 16.5 - 0.2827, accuracy: 0.001)
        XCTAssertEqual(labelTop(.accessibility5, scale: 3, ascender: 52.2173, height: 68.8844), 16.3333, accuracy: 0.001)

        // No taller line laid out: the style's line is not asked, and nothing changes.
        let large = ZTronSearchFieldMetrics.metrics(forMajorVersion: 17, contentSize: .large, displayScale: 2)
        let plain = Field.tokenPlace(
            large, line: line(17), growth: ZTronLineProbe(), labelHeight: nil, labelRise: 0, scale: 2, styleLine: (16.8946, 22.2871)
        )
        XCTAssertEqual(plain, tokenPlace(large, scale: 2))
    }

    /// UIKit's token label draws its baseline its ascender below its top, on the nearest
    /// pixel: these rows at 3x and at 2x at the twelve content sizes, under Arabic and under
    /// English (17.5, an "H" in a token's label in a probe binary on the iPhone 15 and iPad
    /// (10th generation) simulators). The clone draws the label on the system font's line, so
    /// under Arabic that line starts the difference below the label's top, which is 2 pt
    /// inside the token: whole pixels, where the label centred in its room stood on a half
    /// pixel at the extra-small size and AX5 at 3x.
    func testTheLabelsLineInATokenThatGrew() {
        let measured: [(scale: CGFloat, arabic: [CGFloat], english: [CGFloat])] = [
            (3, [42, 45, 48, 51, 57, 62, 68, 83, 98, 118, 139, 157], [40, 43, 46, 49, 54, 60, 66, 80, 94, 114, 134, 151]),
            (2, [28, 30, 32, 34, 38, 42, 46, 55, 65, 79, 93, 104], [27, 29, 30, 32, 36, 40, 44, 53, 63, 76, 90, 101]),
        ]
        for (scale, arabic, english) in measured {
            for (index, size) in ZTronSearchFieldMetrics.ContentSize.allCases.enumerated() {
                let label = "\(size) at \(Int(scale))x"
                let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: 17, contentSize: size, displayScale: scale)
                let system = line(metrics.fontSize)
                let style = Self.arabicLines[index]
                XCTAssertEqual((system.ascender * scale).rounded(), english[index], label)
                XCTAssertEqual((style.ascender * scale).rounded(), arabic[index], label)
                let drop = Field.labelLineDrop(ascender: style.ascender, drawnAscender: system.ascender, scale: scale)
                XCTAssertEqual(drop * scale, arabic[index] - english[index], accuracy: 0.0001, label)
                let growth = ZTronLineProbe(height: style.line - system.height, baseline: style.ascender - system.ascender)
                let place = Field.tokenPlace(
                    metrics, line: system, growth: growth, labelHeight: nil, labelRise: growth.baseline, scale: scale,
                    styleLine: (style.ascender, style.line)
                )
                XCTAssertEqual((place.labelLineTop ?? -1) * scale, 2 * scale + arabic[index] - english[index], accuracy: 0.0001, label)
                // The line stays inside the token: its own height below its top is no lower than the token's bottom.
                XCTAssertLessThanOrEqual((place.labelLineTop ?? 0) + system.height, place.height + 0.001, label)
                // No taller line, or one the style's line is not known for: centred, as before.
                XCTAssertNil(tokenPlace(metrics, scale: scale).labelLineTop, label)
                XCTAssertNil(tokenPlace(metrics, scale: scale, growth: growth).labelLineTop, label)
            }
        }
        XCTAssertEqual(Field.labelLineDrop(ascender: 16.8946, drawnAscender: 16.1865, scale: 0), 0)
    }

    /// A symbol's advance from a line of copies of it: the line is the advances and at most a
    /// pixel more. "map" at 14 pt at 3x: 32 copies 458.67 pt, 43 px each, where the text of
    /// one is 44 px wide; at 19 pt 629.67 pt, 59 px each and a pixel over.
    func testASymbolsAdvanceFromALineOfCopies() {
        XCTAssertEqual(ZTronSymbolAdvance.width(ofRun: 458.0 + 2.0 / 3, copies: 32, scale: 3) ?? 0, 43.0 / 3, accuracy: 0.0001)
        XCTAssertEqual(ZTronSymbolAdvance.width(ofRun: 629.0 + 2.0 / 3, copies: 32, scale: 3) ?? 0, 59.0 / 3, accuracy: 0.0001)
        // Eight copies, with and without the pixel over.
        XCTAssertEqual(ZTronSymbolAdvance.width(ofRun: 8 * 43.0 / 3, copies: 8, scale: 3) ?? 0, 43.0 / 3, accuracy: 0.0001)
        XCTAssertEqual(ZTronSymbolAdvance.width(ofRun: (8 * 43.0 + 1) / 3, copies: 8, scale: 3) ?? 0, 43.0 / 3, accuracy: 0.0001)
        XCTAssertEqual(ZTronSymbolAdvance.width(ofRun: (8 * 29.0 + 1) / 2, copies: 8, scale: 2) ?? 0, 14.5, accuracy: 0.0001)
        XCTAssertNil(ZTronSymbolAdvance.width(ofRun: 0, copies: 8, scale: 3))
        XCTAssertNil(ZTronSymbolAdvance.width(ofRun: 100, copies: 0, scale: 3))
        XCTAssertNil(ZTronSymbolAdvance.width(ofRun: 100, copies: 8, scale: 0))
        XCTAssertNil(ZTronSymbolAdvance.width(ofRun: .infinity, copies: 8, scale: 3))
        XCTAssertEqual(ZTronSymbolAdvance.copies, 8)
    }

    /// Text that the text area's edge cuts fades out while the field is not editing: "harbor"
    /// after a token at AX5 on the iPhone 15 (the area 301.67 pt wide, the text from 160 pt
    /// on and wider than what is left). Text that fits, an editing field, an empty text and a
    /// measurement of another text do not fade.
    func testTextCutByTheAreasEdgeFadesWhileNotEditing() {
        XCTAssertTrue(Field.isCut(from: 160, to: 340, areaWidth: 301.667))
        XCTAssertTrue(Field.isCut(from: -30, to: 120, areaWidth: 301.667))
        XCTAssertFalse(Field.isCut(from: 160, to: 301.667, areaWidth: 301.667), "ends at the edge")
        XCTAssertFalse(Field.isCut(from: 0, to: 120, areaWidth: 301.667))
        XCTAssertFalse(Field.isCut(from: 310, to: 400, areaWidth: 301.667), "wholly beyond the edge: not shown at all")
        XCTAssertFalse(Field.isCut(from: -80, to: -5, areaWidth: 301.667))
        XCTAssertFalse(Field.isCut(from: 10, to: 10, areaWidth: 301.667))
        XCTAssertFalse(Field.isCut(from: 0, to: 50, areaWidth: 0))

        let cut = ZTronPlacedText(text: "harbor", width: 180, isCut: true)
        XCTAssertTrue(Field.fadesCutText(isEditing: false, text: "harbor", placed: cut))
        XCTAssertFalse(Field.fadesCutText(isEditing: true, text: "harbor", placed: cut))
        XCTAssertFalse(Field.fadesCutText(isEditing: false, text: "harbo", placed: cut), "measured for another text")
        XCTAssertFalse(Field.fadesCutText(isEditing: false, text: "harbor", placed: ZTronPlacedText(text: "harbor", width: 180)))
        XCTAssertFalse(Field.fadesCutText(isEditing: false, text: "harbor", placed: nil))
        XCTAssertFalse(Field.fadesCutText(isEditing: false, text: "", placed: ZTronPlacedText(text: "", width: 0, isCut: true)))
    }

    /// Where the font's line or the screen's scale is not known the token keeps its sampled
    /// place, grown for a taller label as before, and nothing is drawn off the grid.
    func testTheTokenKeepsItsSampledPlaceWithoutALineOrAScale() {
        let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: 18, contentSize: .xLarge)
        let noLine = Field.tokenPlace(metrics, line: nil, growth: ZTronLineProbe(), labelHeight: nil, labelRise: 0, scale: 3)
        XCTAssertEqual(noLine.top, metrics.tokenTop)
        XCTAssertEqual(noLine.height, metrics.tokenHeight)
        XCTAssertEqual(noLine.pixelTop, metrics.tokenTop)
        XCTAssertEqual(noLine.fraction, 0)
        let noScale = Field.tokenPlace(
            ZTronSearchFieldMetrics.metrics(forMajorVersion: 18, contentSize: .large), line: line(17), growth: ZTronLineProbe(),
            labelHeight: 22.333333, labelRise: 0.66, scale: 0
        )
        XCTAssertEqual(noScale.top, 5, accuracy: 0.001)
        XCTAssertEqual(noScale.height, 26.333333, accuracy: 0.001)
        XCTAssertEqual(noScale.labelOffset, 0.66 - 1.0, accuracy: 0.001)
        XCTAssertEqual(noScale.fraction, 0)
    }

    /// A token off the grid keeps its icon on the pixel on 17 and has it resampled with the
    /// label on 18 (measured); 26 and 27 are not measured and stay as 17.
    func testWhereTheTokenIconIsResampledWithTheLabel() {
        let resampled = ZTronSearchFieldMetrics.sampledMajorVersions.filter {
            ZTronSearchFieldMetrics.metrics(forMajorVersion: $0, contentSize: .large).tokenIconResampledWithLabel
        }
        XCTAssertEqual(resampled, [18])
    }

    /// A screen's scale picks the major's table sampled at that scale, where there is one; a
    /// scale no table was sampled at, or none, gives the full sample's.
    func testTheMetricsOfAScreenScale() {
        for major in ZTronSearchFieldMetrics.sampledMajorVersions {
            for size in ZTronSearchFieldMetrics.ContentSize.allCases {
                let full = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: size)
                let sampledAt = CGFloat(ZTronSearchFieldMetrics.sampledScales[major] ?? 3)
                XCTAssertEqual(ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: size, displayScale: sampledAt), full)
                XCTAssertEqual(ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: size, displayScale: nil), full)
                XCTAssertEqual(ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: size, displayScale: 0), full)
                XCTAssertEqual(ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: size, displayScale: 7), full)
                XCTAssertEqual(ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: size, displayScale: .infinity), full)
                // A table of another scale keeps what does not depend on the screen.
                let other = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: size, displayScale: sampledAt == 3 ? 2 : 3)
                XCTAssertEqual(other.fontSize, full.fontSize, "iOS \(major) \(size)")
                XCTAssertEqual(other.tokenFontSize, full.tokenFontSize, "iOS \(major) \(size)")
                XCTAssertEqual(other.fontWeight, full.fontWeight, "iOS \(major) \(size)")
                XCTAssertEqual(other.material, full.material, "iOS \(major) \(size)")
                XCTAssertEqual(other.textBaselineFromFontLine, full.textBaselineFromFontLine, "iOS \(major) \(size)")
            }
        }
    }

    /// A value a hair above a pixel is on it; anything more is the next pixel.
    /// A table sampled at another screen scale holds, at every content size, the token place
    /// and the baseline the rules give at that scale from the table's own field height: the
    /// rules were found on 3x samples and two 2x measurements, and every later sample tests
    /// them. The lookup gives that table's lengths with the major's design flags.
    func testTheRulesGiveTheTablesOfOtherScales() {
        var tables = 0
        for major in ZTronSearchFieldMetrics.sampledMajorVersions {
            for scale in 1...3 {
                guard let table = ZTronSearchFieldMetrics.sampled(forMajorVersion: major, scale: scale) else { continue }
                tables += 1
                XCTAssertNotEqual(ZTronSearchFieldMetrics.sampledScales[major], scale, "iOS \(major)")
                for size in ZTronSearchFieldMetrics.ContentSize.allCases {
                    let label = "iOS \(major) \(size) at \(scale)x"
                    guard let sampled = table[size] else { XCTFail("no entry: \(label)"); continue }
                    let full = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: size)
                    let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: size, displayScale: CGFloat(scale))
                    XCTAssertEqual(metrics.fieldHeight, sampled.fieldHeight, label)
                    XCTAssertEqual(metrics.textLeading, sampled.textLeading, label)
                    XCTAssertEqual(metrics.tokenTextSpacing, sampled.tokenTextSpacing, label)
                    XCTAssertEqual(metrics.clearButtonWidth, sampled.clearButtonWidth, label)
                    XCTAssertEqual(metrics.textBaselineFromFontLine, full.textBaselineFromFontLine, label)
                    XCTAssertEqual(metrics.rightToLeftRowFloorsToPixels, full.rightToLeftRowFloorsToPixels, label)
                    XCTAssertEqual(metrics.tokenIconResampledWithLabel, full.tokenIconResampledWithLabel, label)
                    let place = tokenPlace(metrics, scale: CGFloat(scale))
                    XCTAssertEqual(place.top, sampled.tokenTop, accuracy: 0.001, label)
                    XCTAssertEqual(place.height, sampled.tokenHeight, accuracy: 0.001, label)
                    if metrics.textBaselineFromFontLine {
                        XCTAssertEqual(baseline(metrics, scale: CGFloat(scale)), sampled.baseline, accuracy: 0.01, label)
                    }
                }
            }
        }
        // 17's 2x table, sampled on the iPad (10th generation) on 2026-12-23.
        XCTAssertGreaterThanOrEqual(tables, 1)
        let large = ZTronSearchFieldMetrics.metrics(forMajorVersion: 17, contentSize: .large, displayScale: 2)
        XCTAssertEqual(large.tokenTextSpacing, 3.0, accuracy: 0.001)
        XCTAssertEqual(large.textLeading, 31.5, accuracy: 0.001)
        XCTAssertEqual(large.tokenTop, 5.6865, accuracy: 0.0001)
        XCTAssertEqual(ZTronSearchFieldMetrics.metrics(forMajorVersion: 17, contentSize: .xSmall, displayScale: 2).clearButtonWidth, 16.0, accuracy: 0.001)
        XCTAssertEqual(ZTronSearchFieldMetrics.metrics(forMajorVersion: 17, contentSize: .large, displayScale: 3).tokenTextSpacing, 2.667, accuracy: 0.001)
    }

    /// Under a range selection the selected fill is on its pixel; without one, and unselected,
    /// it takes the token's rise.
    func testARangeSelectionsFillStaysOnThePixelGrid() {
        XCTAssertEqual(ZTronSearchField<CatalogSchema>.tokenFillRise(underRangeSelection: true, subpixelRise: 0.1865), 0)
        XCTAssertEqual(ZTronSearchField<CatalogSchema>.tokenFillRise(underRangeSelection: false, subpixelRise: 0.1865), 0.1865)
        XCTAssertEqual(ZTronSearchField<CatalogSchema>.tokenFillRise(underRangeSelection: true, subpixelRise: 0), 0)
    }

    /// Which selections the reference shows as a range selection: after a backspace or a tap
    /// with deletion on; not after a conversion or with deletion off. A host's veto changes
    /// nothing: one that allows everything leaves the field as it is without it.
    func testWhichSelectionsAreRangeSelections() {
        typealias Core = ZTronSearchFieldCore<CatalogSchema>
        let maps = CatalogToken(kind: .kind(.map), text: "Maps")
        let tips = CatalogToken(kind: .kind(.map), text: "Tips")
        var policies = Core.Policies()
        policies.behavior.conversionSelectsToken = true
        func editing(_ tokens: [CatalogToken]) -> Core {
            var core = Core(tokens: tokens)
            _ = core.focusChanged(to: true, policies: policies, beginRequested: true)
            return core
        }

        var core = editing([maps, tips])
        XCTAssertFalse(core.showsRangeSelection(policies: policies), "nothing is selected")
        _ = core.deleteBackwardAtStart(policies: policies)
        XCTAssertEqual(core.selection, [tips.id])
        XCTAssertTrue(core.showsRangeSelection(policies: policies), "backspace")
        _ = core.tapToken(maps.id, policies: policies)
        XCTAssertTrue(core.showsRangeSelection(policies: policies), "tap")

        var off = policies
        off.deletion = .disabled
        XCTAssertFalse(core.showsRangeSelection(policies: off), "deletion off")
        var vetoing = policies
        vetoing.onTokenDelete = { _ in true }
        XCTAssertTrue(core.showsRangeSelection(policies: vetoing), "a veto that allows everything")
        vetoing.onTokenDelete = { _ in false }
        XCTAssertTrue(core.showsRangeSelection(policies: vetoing), "a veto is not asked before the delete key")

        // A conversion leaves its token selected without a range selection, until something
        // else selects.
        var converting = policies
        converting.textToToken = { $0 == "a" ? tips : nil }
        var typed = editing([maps])
        _ = typed.inputChanged(to: typed.buffer + "a", policies: converting)
        XCTAssertEqual(typed.selection, [tips.id])
        XCTAssertFalse(typed.showsRangeSelection(policies: converting), "after a conversion")
        typed.adopt(text: "", tokens: typed.tokens, selection: typed.selection, policies: converting)
        XCTAssertFalse(typed.showsRangeSelection(policies: converting), "the host's bindings read back")
        _ = typed.tapToken(maps.id, policies: converting)
        XCTAssertTrue(typed.showsRangeSelection(policies: converting), "a tap after a conversion")

        // The host's conversion through the bindings is the same thing.
        var bound = editing([maps])
        _ = bound.inputChanged(to: bound.buffer + "a", policies: policies)
        bound.adopt(text: "", tokens: [maps, tips], policies: policies)
        XCTAssertEqual(bound.selection, [tips.id])
        XCTAssertFalse(bound.showsRangeSelection(policies: policies), "after the host's conversion")
    }

    /// What is fitted to the sampled lengths to the pixel (the glyph's mask) is used where the
    /// screen's scale was sampled: the full sample's scale, and every scale with a table.
    func testWhichScreenScalesAreSampled() {
        typealias Metrics = ZTronSearchFieldMetrics
        XCTAssertFalse(Metrics.sampledScales.isEmpty)
        for (major, fullScale) in Metrics.sampledScales {
            XCTAssertTrue(Metrics.isSampled(forMajorVersion: major, displayScale: CGFloat(fullScale)), "\(major) at its full sample's scale")
            for scale in 1...3 where scale != fullScale {
                XCTAssertEqual(
                    Metrics.isSampled(forMajorVersion: major, displayScale: CGFloat(scale)),
                    Metrics.sampled(forMajorVersion: major, scale: scale) != nil, "\(major) at \(scale)x"
                )
            }
            XCTAssertFalse(Metrics.isSampled(forMajorVersion: major, displayScale: 0))
        }
        // 17's 2x table (the iPad (10th generation), 2026-12-23); no major was sampled at 1x.
        XCTAssertTrue(Metrics.isSampled(forMajorVersion: 17, displayScale: 2))
        XCTAssertFalse(Metrics.isSampled(forMajorVersion: 17, displayScale: 1))
    }

    /// 2026-12-23, AX5 on 17.5, 18.6 and 27.0: the reference hides the glyph of a field that is
    /// edited, empty or not, and its placeholder starts where content does; the glyph is back
    /// when the field is left empty. At the sizes that keep the glyph with content, editing
    /// changes nothing.
    func testAnEditedFieldHidesTheGlyphAtTheLargestContentSizes() {
        XCTAssertFalse(Field.glyphIsVisible(showsGlyphWithContent: false, hasContent: false, isEditing: true))
        XCTAssertFalse(Field.glyphIsVisible(showsGlyphWithContent: false, hasContent: true, isEditing: true))
        XCTAssertTrue(Field.glyphIsVisible(showsGlyphWithContent: false, hasContent: false, isEditing: false))
        XCTAssertTrue(Field.glyphIsVisible(showsGlyphWithContent: true, hasContent: false, isEditing: true))
        XCTAssertTrue(Field.glyphIsVisible(showsGlyphWithContent: true, hasContent: true, isEditing: true))

        for major in [17, 18] {
            let ax5 = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: .accessibility5)
            XCTAssertLessThan(ax5.contentLeading, ax5.textLeading, "\(major): content starts in the glyph's room")
            XCTAssertEqual(Field.rowLeading(ax5, hasContent: false, glyphIsVisible: true), ax5.textLeading)
            XCTAssertEqual(Field.rowLeading(ax5, hasContent: false, glyphIsVisible: false), ax5.contentLeading)
            XCTAssertEqual(Field.rowLeading(ax5, hasContent: true, glyphIsVisible: false), ax5.contentLeading)
            let large = ZTronSearchFieldMetrics.metrics(forMajorVersion: major, contentSize: .large)
            XCTAssertEqual(Field.rowLeading(large, hasContent: false, glyphIsVisible: true), large.textLeading)
            XCTAssertEqual(Field.rowLeading(large, hasContent: true, glyphIsVisible: true), large.contentLeading)
        }
    }

    /// 2026-12-23, AX5 on 17.5: a token cut at the width limit keeps its icon and label at its
    /// leading edge.
    func testACutTokensLabelStartsAtTheTokensLeadingEdge() {
        XCTAssertEqual(Field.tokenContentAlignment, .leading)
    }

    func testThePixelCeiling() {
        XCTAssertEqual(Field.pixelCeiling(20.5, scale: 2), 20.5)
        XCTAssertEqual(Field.pixelCeiling(20.5000001, scale: 2), 20.5)
        XCTAssertEqual(Field.pixelCeiling(20.2866, scale: 2), 20.5)
        XCTAssertEqual(Field.pixelCeiling(20.2866, scale: 3), 20.0 + 1.0 / 3, accuracy: 0.000001)
        XCTAssertEqual(Field.pixelCeiling(13.3301, scale: 3), 13.0 + 1.0 / 3, accuracy: 0.000001)
    }
}
