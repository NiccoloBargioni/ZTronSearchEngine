import Foundation
import XCTest
@testable import ZTronSearchEngineUI

/// Finding D36 of Verification/TWO_LENS_VERIFICATION_2026-11-20.md, and the regression the first
/// fix of it caused (ParityHost/MEASUREMENTS.md, section 6.1): the asset catalog carried the colors
/// of one iOS version for every version, so installing the iOS 27 sample turned the iOS 17 and 18
/// field white. The colors are now sampled per iOS major like the metrics: one colorset per color
/// and sampled major, named `<color>-<major>`, chosen at run time with the metrics' own
/// `nearestSampledVersion` rule.
///
/// These tests read the samples and the catalog from the repository, so they run on macOS without
/// an asset bundle, and hold the iOS 17 and 18 colorsets to the values committed on `main` before
/// the iOS 26/27 samples existed, so a regeneration can never move them without being noticed.
final class Findings_ParityColorsTests: XCTestCase {
    private static let colors = ["searchFieldFill", "tokenFill", "tokenText", "tokenSelectedFill", "tokenSelectedText", "placeholderText", "clearGlyph"]
    private static let appearances = ["light", "dark", "lightHighContrast", "darkHighContrast"]
    private let root = UIFixtures.packageRoot()

    private var catalog: URL { root.appendingPathComponent("Sources/ZTronSearchEngineUI/Resources/Colors.xcassets") }
    private var samples: URL { root.appendingPathComponent("ParityHost/Samples") }

    /// The sampled majors: every `ParityHost/Samples/ios-<major>.json`.
    private func sampledMajors() throws -> [Int] {
        let files = try FileManager.default.contentsOfDirectory(atPath: samples.path)
        return files.compactMap { name -> Int? in
            guard name.hasPrefix("ios-"), name.hasSuffix(".json") else { return nil }
            return Int(name.dropFirst(4).dropLast(5))
        }.sorted()
    }

    /// color -> appearance -> [r, g, b, a] as the sample records it.
    private func sampleColors(major: Int) throws -> [String: [String: [Double]]] {
        let data = try Data(contentsOf: samples.appendingPathComponent("ios-\(major).json"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var colors = try XCTUnwrap(json["colors"] as? [String: [String: [Double]]], "ios-\(major).json has no colors")
        // The search glyph's tint is recorded with the other tints.
        for (name, value) in json["otherColors"] as? [String: [String: [Double]]] ?? [:] where colors[name] == nil {
            colors[name] = value
        }
        // On a glass material the color drawn is the rendered one (the declared color passes
        // through the glass's vibrancy): the generator takes `renderedColors` where it has them.
        if let defaults = json["defaults"] as? [String: Any], defaults["backgroundMaterial"] as? String == "glass",
           let rendered = json["renderedColors"] as? [String: [String: [Double]]] {
            for (appearance, byColor) in rendered {
                for (name, value) in byColor { colors[name, default: [:]][appearance] = value }
            }
        }
        return colors
    }

    /// appearance -> [r, g, b, a] of one colorset of the catalog, or nil when it does not exist.
    private func catalogColors(set name: String) throws -> [String: [Double]]? {
        let url = catalog.appendingPathComponent("\(name).colorset/Contents.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let entries = try XCTUnwrap(json["colors"] as? [[String: Any]])
        var result: [String: [Double]] = [:]
        for entry in entries {
            let appearances = entry["appearances"] as? [[String: String]] ?? []
            let dark = appearances.contains { $0["value"] == "dark" }
            let high = appearances.contains { $0["value"] == "high" }
            let key = dark ? (high ? "darkHighContrast" : "dark") : (high ? "lightHighContrast" : "light")
            let color = try XCTUnwrap(entry["color"] as? [String: Any])
            let components = try XCTUnwrap(color["components"] as? [String: String])
            result[key] = try ["red", "green", "blue", "alpha"].map { try XCTUnwrap(Double(try XCTUnwrap(components[$0]))) }
        }
        return result
    }

    private func assertEqualColors(_ actual: [Double]?, _ expected: [Double], _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let actual else { return XCTFail("\(what): missing", file: file, line: line) }
        XCTAssertEqual(actual.count, 4, what, file: file, line: line)
        for (index, (a, e)) in zip(actual, expected).enumerated() {
            // The generator writes four decimals.
            XCTAssertEqual(a, e, accuracy: 0.00006, "\(what) component \(index)", file: file, line: line)
        }
    }

    // MARK: Every sampled major has its own colorsets, equal to its sample

    func testEverySampledMajorHasItsOwnColorsetsEqualToItsSample() throws {
        let majors = try sampledMajors()
        XCTAssertFalse(majors.isEmpty, "no samples under ParityHost/Samples")
        for major in majors {
            let sampled = try sampleColors(major: major)
            for color in Self.colors {
                let set = try catalogColors(set: "\(color)-\(major)")
                XCTAssertNotNil(set, "the catalog has no colorset \(color)-\(major) for the sampled iOS \(major)")
                for appearance in Self.appearances {
                    let expected = try XCTUnwrap(sampled[color]?[appearance], "ios-\(major).json: \(color) has no \(appearance) variant")
                    assertEqualColors(set?[appearance], expected, "\(color)-\(major) \(appearance)")
                }
            }
        }
    }

    // MARK: The iOS 17 and 18 colorsets keep the values committed on main

    /// The values of `main`'s single catalog (`git show main:Sources/ZTronSearchEngineUI/Resources/
    /// Colors.xcassets/<color>.colorset/Contents.json`), which were iOS 17's and 18's: the two
    /// samples agree on every color.
    private static let committedOnMain: [String: [String: [Double]]] = [
        "searchFieldFill": ["light": [0.4627, 0.4627, 0.5020, 0.1200], "dark": [0.4627, 0.4627, 0.5020, 0.2400],
                            "lightHighContrast": [0.4627, 0.4627, 0.5020, 0.2000], "darkHighContrast": [0.4627, 0.4627, 0.5020, 0.3200]],
        "tokenFill": ["light": [0.5569, 0.5569, 0.5765, 1], "dark": [0.5569, 0.5569, 0.5765, 1],
                      "lightHighContrast": [0.4235, 0.4235, 0.4392, 1], "darkHighContrast": [0.4235, 0.4235, 0.4392, 1]],
        "tokenText": ["light": [1, 1, 1, 1], "dark": [1, 1, 1, 1], "lightHighContrast": [1, 1, 1, 1], "darkHighContrast": [1, 1, 1, 1]],
        "tokenSelectedFill": ["light": [0, 0.4784, 1, 1], "dark": [0.0392, 0.5176, 1, 1],
                              "lightHighContrast": [0, 0.2510, 0.8667, 1], "darkHighContrast": [0, 0.2510, 0.8667, 1]],
        "tokenSelectedText": ["light": [1, 1, 1, 1], "dark": [1, 1, 1, 1], "lightHighContrast": [1, 1, 1, 1], "darkHighContrast": [1, 1, 1, 1]],
        "placeholderText": ["light": [0.2353, 0.2353, 0.2627, 0.6000], "dark": [0.9216, 0.9216, 0.9608, 0.6000],
                            "lightHighContrast": [0.2353, 0.2353, 0.2627, 0.8000], "darkHighContrast": [0.9216, 0.9216, 0.9608, 0.6980]],
        "clearGlyph": ["light": [0.2353, 0.2353, 0.2627, 0.6000], "dark": [0.9216, 0.9216, 0.9608, 0.6000],
                       "lightHighContrast": [0.2353, 0.2353, 0.2627, 0.8000], "darkHighContrast": [0.9216, 0.9216, 0.9608, 0.6980]],
    ]

    func testTheIOS17And18ColorsetsKeepTheValuesCommittedOnMain() throws {
        for major in [17, 18] {
            for color in Self.colors {
                let set = try catalogColors(set: "\(color)-\(major)")
                XCTAssertNotNil(set, "the catalog has no colorset \(color)-\(major)")
                for appearance in Self.appearances {
                    assertEqualColors(set?[appearance], try XCTUnwrap(Self.committedOnMain[color]?[appearance]), "\(color)-\(major) \(appearance) against main")
                }
            }
        }
    }

    // MARK: The lookup follows the metrics' nearest-sampled-version rule

    func testTheColorNameFollowsTheNearestSampledVersion() throws {
        let majors = try sampledMajors()
        XCTAssertEqual(ZTronSearchFieldMetrics.sampledColorVersions, majors, "the generated list of sampled color versions is the list of samples")
        for (running, expected) in [(15, 17), (16, 17), (17, 17), (18, 18), (26, 26), (27, 27), (28, 27)] {
            XCTAssertEqual(ZTronSearchColor.searchFieldFill.assetName(forMajorVersion: running), "searchFieldFill-\(expected)", "iOS \(running)")
        }
    }
}
