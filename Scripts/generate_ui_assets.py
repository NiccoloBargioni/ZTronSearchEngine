#!/usr/bin/env python3
"""Generates the UI product's asset catalog and metrics table from UIKit samples.

The search field's colors and metrics are sampled from UIKit by the parity host, never typed
from memory (specification section 12.4). The sampler (ParityHost/Tools/sample.sh) writes one
JSON file per iOS major version into ParityHost/Samples/; this script turns them into

  Sources/ZTronSearchEngineUI/Resources/Colors.xcassets   (one colorset per color and sampled major: <color>-<major>)
  Sources/ZTronSearchEngineUI/ZTronSearchFieldMetrics+Sampled.swift

Usage: python3 Scripts/generate_ui_assets.py [--samples ParityHost/Samples] [--check]

--check regenerates in memory and exits non-zero when the committed files differ: the build
step that fails when a sampled value drifts.

A sample file holds:
  majorVersion          the iOS major version it was sampled on
  colors                name -> appearance -> [red, green, blue, alpha] in sRGB
  metricsByContentSize  content size -> metric -> points (or seconds, for durations)
  behavior              what the reference does where the specification says "recorded"
  defaults              textFont and cancelFont (their weight=...), backgroundMaterial
                        (fill or glass), cancelTitle (empty for a symbol button) and
                        rightToLeftContentAlignment (the edge the content stands against under
                        a right-to-left interface): the design of the major as a whole
The sampler also records where each value came from (sampledOn, colorSources, defaults,
rects, notes); those are for people and for the checks below.

UIKit lays the field out on the screen's pixels, so some lengths differ between a 3x and a 2x
screen by a fraction of a point (the extra-small clear button is 16.67 pt wide at 3x and 16.0
at 2x). ParityHost/Samples/ios-<major>@<scale>x.json (`Tools/sample.sh --metrics-only`) holds
metricsByContentSize alone, sampled on a screen of another scale than the major's full sample;
each becomes a second table of the major, which the product uses on screens of that scale.
"""
import argparse
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
COLOR_NAMES = ["searchFieldFill", "tokenFill", "tokenText", "tokenSelectedFill", "tokenSelectedText", "placeholderText", "clearGlyph", "glyph"]
# Colors the sampler records under otherColors (the tint of a view rather than a fill it draws).
OTHER_COLOR_NAMES = {"glyph"}
# UIFont.Weight raw values (as the sampler prints them) and the SwiftUI weight of each.
FONT_WEIGHTS = [(-0.8, ".ultraLight"), (-0.6, ".thin"), (-0.4, ".light"), (0.0, ".regular"),
                (0.23, ".medium"), (0.3, ".semibold"), (0.4, ".bold"), (0.56, ".heavy"), (0.62, ".black")]
MATERIALS = ["fill", "glass"]
ALIGNMENTS = ["left", "right"]
APPEARANCES = ["light", "dark", "lightHighContrast", "darkHighContrast"]
CONTENT_SIZES = [
    "xSmall", "small", "medium", "large", "xLarge", "xxLarge", "xxxLarge",
    "accessibility1", "accessibility2", "accessibility3", "accessibility4", "accessibility5",
]
# The arguments of ZTronSearchFieldMetrics.init, in order: (field, key of the sample's metrics,
# kind). A length is in points, a duration in seconds, a scale is the index of an SF Symbol
# scale (0 small, 1 medium, 2 large) and a flag is 0 or 1.
METRIC_FIELDS = [
    ("fieldHeight", "fieldHeight", "length"), ("cornerRadius", "cornerRadius", "length"),
    ("glyphLeading", "glyphLeading", "length"), ("glyphTop", "glyphTop", "length"),
    ("glyphWidth", "glyphWidth", "length"), ("glyphHeight", "glyphHeight", "length"),
    ("glyphScale", "glyphShownScaleIndex", "scale"), ("showsGlyphWithContent", "glyphShownWithContent", "flag"),
    ("textLeading", "textLeading", "length"), ("contentLeading", "contentLeading", "length"),
    ("textTrailing", "textTrailing", "length"), ("textTrailingWithClearButton", "textTrailingWithClearButton", "length"),
    ("baseline", "baseline", "length"), ("fontSize", "fontSize", "length"),
    ("clearButtonWidth", "clearButtonWidth", "length"), ("clearButtonHeight", "clearButtonHeight", "length"),
    ("clearButtonTop", "clearButtonTop", "length"), ("clearButtonTrailing", "clearButtonTrailing", "length"),
    ("clearButtonScale", "clearScaleIndex", "scale"),
    ("tokenHeight", "tokenHeight", "length"), ("tokenTop", "tokenTop", "length"),
    ("tokenCornerRadius", "tokenCornerRadius", "length"), ("tokenHorizontalPadding", "tokenHorizontalPadding", "length"),
    ("tokenIconSpacing", "tokenIconSpacing", "length"), ("tokenLabelTop", "tokenLabelTop", "length"),
    ("tokenFontSize", "tokenFontSize", "length"), ("tokenSpacing", "tokenSpacing", "length"),
    ("tokenLeadingInset", "tokenLeadingInset", "length"), ("tokenTextSpacing", "tokenToTextSpacing", "length"),
    ("tokenWidthLimitShare", "tokenWidthLimitShare", "length"), ("tokenWidthLimitExtra", "tokenWidthLimitExtra", "length"),
    ("caretRoomAfterToken", "caretRoomAfterToken", "length"),
    ("caretRoomAfterText", "caretRoomAfterText", "length"), ("overflowFadeLength", "overflowFadeLength", "length"),
    ("cancelButtonSpacing", "cancelButtonSpacing", "length"), ("cancelButtonTop", "cancelButtonTop", "length"),
    ("cancelButtonHeight", "cancelButtonHeight", "length"), ("cancelTitleTop", "cancelTitleTop", "length"),
    ("cancelTitleHeight", "cancelTitleHeight", "length"), ("cancelFontSize", "cancelFontSize", "length"),
    ("tokenInsertionDuration", "tokenInsertionDuration", "duration"),
    ("cancelAnimationDuration", "cancelAnimationDuration", "duration"),
]
SYMBOL_SCALES = [".small", ".medium", ".large"]
BEHAVIOR_FIELDS = ["clearRemovesTokens", "clearBeginsEditing", "typingReplacesSelectedTokens", "submitKeepsEditing", "conversionSelectsToken"]


class SampleError(Exception):
    pass


SCALE_SAMPLE = re.compile(r"^ios-(\d+)@(\d+)x\.json$")
# What does not depend on the screen: a sample of another scale must agree with the full one.
SCALE_FREE_FIELDS = ["fontSize", "tokenFontSize", "cancelFontSize", "glyphShownScaleIndex", "clearScaleIndex", "glyphShownWithContent"]
# Times, not lengths: a table of another scale takes them from the full sample. They are
# measured to a frame, and the run that samples another scale's lengths is not where they are
# settled (18.6 at 2x on a loaded Mac read 50 ms where the full sample has 33).
SCALE_FREE_DURATIONS = ["tokenInsertionDuration", "cancelAnimationDuration"]


def load_samples(directory):
    samples = {}
    for path in sorted(directory.glob("ios-*.json")):
        if "@" in path.name:
            continue
        data = json.loads(path.read_text())
        validate(data, path.name)
        samples[int(data["majorVersion"])] = data
    return samples


def load_scale_samples(directory, samples):
    """(major, scale) -> the metrics sampled on a screen of that scale, for the majors that
    have a full sample at another scale."""
    found = {}
    for path in sorted(directory.glob("ios-*@*.json")):
        match = SCALE_SAMPLE.match(path.name)
        if not match:
            raise SampleError(f"{path.name}: a sample of another scale is named ios-<major>@<scale>x.json")
        major, scale = int(match.group(1)), int(match.group(2))
        data = json.loads(path.read_text())
        if data.get("majorVersion") != major or data.get("sampledOn", {}).get("scale") != scale:
            raise SampleError(f"{path.name}: was not sampled on iOS {major} at {scale}x")
        if major not in samples:
            raise SampleError(f"{path.name}: iOS {major} has no full sample (ios-{major}.json)")
        full = samples[major]
        if full.get("sampledOn", {}).get("scale") == scale:
            raise SampleError(f"{path.name}: ios-{major}.json was sampled at {scale}x itself")
        validate_metrics(data, path.name)
        for size in CONTENT_SIZES:
            for key in SCALE_FREE_FIELDS:
                if abs(data["metricsByContentSize"][size][key] - full["metricsByContentSize"][size][key]) > 0.01:
                    raise SampleError(f"{path.name}: {key} at {size} is not the one of ios-{major}.json")
            for key in SCALE_FREE_DURATIONS:
                data["metricsByContentSize"][size][key] = full["metricsByContentSize"][size][key]
        found[(major, scale)] = data
    return found


def sample_color(sample, color):
    """The color by appearance. On a glass material the declared colors pass through the
    glass's vibrancy, so the color drawn is the one the sampler recovered from rendering
    (renderedColors: the color over black and over white, solved for color and opacity);
    on a plain fill the declared color is what is drawn, and is taken as declared."""
    declared = dict(sample.get("otherColors" if color in OTHER_COLOR_NAMES else "colors", {}).get(color, {}))
    if sample.get("defaults", {}).get("backgroundMaterial") == "glass":
        for appearance, colors in sample.get("renderedColors", {}).items():
            if color in colors:
                declared[appearance] = colors[color]
    return declared


def font_weight(sample, key):
    """The SwiftUI weight of a sampled font (`.SFUI-Medium 17.0 weight=0.23 ...`)."""
    match = re.search(r"weight=(-?[0-9.]+)", sample.get("defaults", {}).get(key, ""))
    if not match:
        raise SampleError(f"defaults.{key} records no font weight")
    value = float(match.group(1))
    nearest = min(FONT_WEIGHTS, key=lambda entry: abs(entry[0] - value))
    if abs(nearest[0] - value) > 0.02:
        raise SampleError(f"defaults.{key} has weight {value}, not one of UIFont's")
    return nearest[1]


def cancel_is_symbol(sample):
    """The Cancel button shows a symbol, not a title: the sampler found no title in it (iOS 26
    and later, an xmark in a glass circle as wide as it is tall)."""
    return sample.get("defaults", {}).get("cancelTitle", "") == ""


def validate(sample, name):
    """A sample must carry everything the product is generated from, and nothing provisional."""
    if sample.get("provisional"):
        raise SampleError(f"{name} is a provisional placeholder, not a sample of UIKit: run ParityHost/Tools/sample.sh")
    for key in ("textFont", "cancelFont"):
        try:
            font_weight(sample, key)
        except SampleError as error:
            raise SampleError(f"{name}: {error}")
    if sample.get("defaults", {}).get("backgroundMaterial") not in MATERIALS:
        raise SampleError(f"{name}: defaults.backgroundMaterial is not one of {MATERIALS}")
    if sample.get("defaults", {}).get("rightToLeftContentAlignment") not in ALIGNMENTS:
        raise SampleError(f"{name}: defaults.rightToLeftContentAlignment is not one of {ALIGNMENTS}")
    for flag in ("typedParagraphFollowsKeyboard", "tokenTouchSelectsAnywhere", "caretAfterOppositeRunAtRowStart", "idleRowShowsStart",
                 "clearStripSameInBothDirections", "lightGlassVibrancy", "rightToLeftRowFloorsToPixels",
                 "textBaselineFromFontLine", "tokenIconResampledWithLabel"):
        if not isinstance(sample.get("defaults", {}).get(flag), bool):
            raise SampleError(f"{name}: defaults.{flag} is not recorded as true or false")
    offset = sample.get("defaults", {}).get("cancelSymbolOffset")
    if isinstance(offset, bool) or not isinstance(offset, (int, float)) or abs(offset) > 2:
        raise SampleError(f"{name}: defaults.cancelSymbolOffset is not a length in points (at most 2)")
    for color in COLOR_NAMES:
        for appearance in APPEARANCES:
            components = sample_color(sample, color).get(appearance)
            if not isinstance(components, list) or len(components) != 4:
                raise SampleError(f"{name}: color {color} has no {appearance} variant")
    validate_metrics(sample, name)
    for field in BEHAVIOR_FIELDS:
        if not isinstance(sample.get("behavior", {}).get(field), bool):
            raise SampleError(f"{name}: behavior.{field} was not recorded")


def validate_metrics(sample, name):
    """Every content size carries every metric the product's table is written from."""
    sizes = sample.get("metricsByContentSize", {})
    for size in CONTENT_SIZES:
        if size not in sizes:
            raise SampleError(f"{name}: no metrics for content size {size}")
        for _, key, kind in METRIC_FIELDS:
            value = sizes[size].get(key)
            if not isinstance(value, (int, float)):
                raise SampleError(f"{name}: content size {size} has no metric {key}")
            if kind == "scale" and value not in (0, 1, 2):
                raise SampleError(f"{name}: {key} is {value} at {size}, not the index of a symbol scale")
            if kind == "flag" and value not in (0, 1):
                raise SampleError(f"{name}: {key} is {value} at {size}, not a flag")
        # The symbols are drawn at the body font's point size; the layout relies on it.
        metrics = sizes[size]
        for key in ("clearPointSize", "tokenIconShownPointSize"):
            if abs(metrics.get(key, -1) - metrics["fontSize"]) > 0.01:
                raise SampleError(f"{name}: {key} is {metrics.get(key)} at {size}, not the font size {metrics['fontSize']}")
        glyph = metrics.get("glyphShownPointSize", -1)
        if abs(glyph - metrics["fontSize"]) > 0.01:
            raise SampleError(f"{name}: the glyph is drawn at {glyph} pt at {size}, not the font size {metrics['fontSize']}")
        if metrics.get("tokenIconShownScaleIndex") != 0:
            raise SampleError(f"{name}: the token icon is not drawn at the small symbol scale at {size}")


def color_entry(components, appearance):
    entry = {
        "color": {
            "color-space": "srgb",
            "components": {
                "red": f"{components[0]:.4f}", "green": f"{components[1]:.4f}",
                "blue": f"{components[2]:.4f}", "alpha": f"{components[3]:.4f}",
            },
        },
        "idiom": "universal",
    }
    appearances = []
    if appearance in ("dark", "darkHighContrast"):
        appearances.append({"appearance": "luminosity", "value": "dark"})
    if appearance in ("lightHighContrast", "darkHighContrast"):
        appearances.append({"appearance": "contrast", "value": "high"})
    if appearances:
        entry["appearances"] = appearances
    return entry


def catalog_files(samples):
    """The asset catalog: one colorset per color and sampled iOS major, named `<color>-<major>`.

    An asset catalog has no variant per OS version, so the version is part of the name and the
    product picks the colorset of the nearest sampled major at run time
    (`ZTronSearchColor.assetName(forMajorVersion:)`), the rule the metrics follow.
    """
    files = {"Contents.json": json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2) + "\n"}
    for version in sorted(samples):
        for name in COLOR_NAMES:
            colors = [color_entry(sample_color(samples[version], name)[appearance], appearance) for appearance in APPEARANCES]
            contents = {"colors": colors, "info": {"author": "xcode", "version": 1}}
            files[f"{name}-{version}.colorset/Contents.json"] = json.dumps(contents, indent=2) + "\n"
    return files


def number(value, digits=6):
    text = f"{float(value):.{digits}f}".rstrip("0").rstrip(".")
    return text if text not in ("", "-0") else "0"


def duration(sample, key):
    """A duration is timed frame by frame at every content size and does not depend on it:
    the median of the sizes, as a whole number of 60 Hz frames."""
    values = sorted(sample["metricsByContentSize"][size][key] for size in CONTENT_SIZES)
    median = values[len(values) // 2]
    return round(median * 60) / 60


def metrics_literal(sample, size, indent):
    metrics = sample["metricsByContentSize"][size]
    arguments = []
    for field, key, kind in METRIC_FIELDS:
        if kind == "scale":
            value = SYMBOL_SCALES[int(metrics[key])]
        elif kind == "flag":
            value = "true" if metrics[key] else "false"
        elif kind == "duration":
            value = number(duration(sample, key))
        else:
            value = number(metrics[key])
        arguments.append(f"{field}: {value}")
    lines = [f"{indent}ZTronSearchFieldMetrics("]
    row = indent + "    "
    for argument in arguments:
        candidate = row + argument + ", "
        if len(candidate) > 118:
            lines.append(row.rstrip())
            row = indent + "    " + argument + ", "
        else:
            row = candidate
    lines.append(row.rstrip().rstrip(","))
    lines.append(f"{indent})")
    return "\n".join(lines)


def metrics_source(samples, scale_samples=None):
    scale_samples = scale_samples or {}
    versions = sorted(samples)
    lines = [
        "import SwiftUI",
        "",
        "// Generated by Scripts/generate_ui_assets.py from ParityHost/Samples. Do not edit by hand:",
        "// re-sample with the parity host (ParityHost/Tools/sample.sh) and run the script again.",
        "",
        "extension ZTronSearchFieldMetrics {",
        "    /// The iOS major versions the UIKit reference was sampled on, ascending.",
        f"    static let sampledVersions: [Int] = [{', '.join(str(version) for version in versions)}]",
        "",
        "    /// The iOS major versions the asset catalog has a colorset of every color for, as",
        "    /// `<color>-<major>`: the same versions, written by the same generator run.",
        f"    static let sampledColorVersions: [Int] = [{', '.join(str(version) for version in versions)}]",
        "",
        "    /// Metrics sampled from the UIKit reference on an iOS major version, by content size.",
        "    static func sampled(forMajorVersion version: Int) -> [ContentSize: ZTronSearchFieldMetrics]? {",
        "        switch version {",
    ]
    for version in versions:
        lines.append(f"        case {version}: return sampled{version}")
    lines += [
        "        default: return nil",
        "        }",
        "    }",
        "",
        "    /// The scale of the screen each major's table was sampled on.",
        "    static let sampledScales: [Int: Int] = ["
        + ", ".join(f"{version}: {int(samples[version].get('sampledOn', {}).get('scale', 3))}" for version in versions) + "]",
        "",
        "    /// Metrics sampled on a screen of another scale than the major's table: UIKit lays the",
        "    /// field out on the screen's pixels, and some lengths differ by a fraction of a point.",
        "    static func sampled(forMajorVersion version: Int, scale: Int) -> [ContentSize: ZTronSearchFieldMetrics]? {",
        "        switch (version, scale) {",
    ]
    for version, scale in sorted(scale_samples):
        lines.append(f"        case ({version}, {scale}): return sampled{version}At{scale}x")
    lines += [
        "        default: return nil",
        "        }",
        "    }",
        "",
        "    /// The newest sampled version at the default content size: what is used when a table",
        "    /// has no entry.",
        "    static let fallback: ZTronSearchFieldMetrics =",
        metrics_literal(samples[versions[-1]], "large", "        "),
    ]
    for version in versions:
        sampled_on = samples[version].get("sampledOn", {})
        lines += [
            "",
            f"    /// Sampled on iOS {sampled_on.get('osVersion', version)} ({sampled_on.get('device', 'simulator')}).",
            f"    private static let sampled{version}: [ContentSize: ZTronSearchFieldMetrics] = [",
        ]
        for size in CONTENT_SIZES:
            lines.append(f"        .{size}:")
            lines.append(metrics_literal(samples[version], size, "            ") + ",")
        lines.append("    ]")
    for version, scale in sorted(scale_samples):
        sample = scale_samples[(version, scale)]
        sampled_on = sample.get("sampledOn", {})
        lines += [
            "",
            f"    /// Sampled on iOS {sampled_on.get('osVersion', version)} at {scale}x ({sampled_on.get('device', 'simulator')}).",
            f"    private static let sampled{version}At{scale}x: [ContentSize: ZTronSearchFieldMetrics] = [",
        ]
        for size in CONTENT_SIZES:
            lines.append(f"        .{size}:")
            lines.append(metrics_literal(sample, size, "            ") + ",")
        lines.append("    ]")
    lines += [
        "}",
        "",
        "extension ZTronSearchFieldDesign {",
        "    /// The font weights and background material sampled on each iOS major version.",
        "    static let sampled: [Int: ZTronSearchFieldDesign] = [",
    ]
    for version in versions:
        sample = samples[version]
        lines.append(
            f"        {version}: ZTronSearchFieldDesign(fontWeight: {font_weight(sample, 'textFont')}, "
            f"cancelFontWeight: {font_weight(sample, 'cancelFont')}, material: .{sample['defaults']['backgroundMaterial']},\n"
            f"            cancelIsSymbol: {'true' if cancel_is_symbol(sample) else 'false'}, "
            f"rightToLeftContentAlignment: .{sample['defaults']['rightToLeftContentAlignment']},\n"
            f"            typedParagraphFollowsKeyboard: {'true' if sample['defaults']['typedParagraphFollowsKeyboard'] else 'false'}, "
            f"tokenTouchSelectsAnywhere: {'true' if sample['defaults']['tokenTouchSelectsAnywhere'] else 'false'},\n"
            f"            caretAfterOppositeRunAtRowStart: {'true' if sample['defaults']['caretAfterOppositeRunAtRowStart'] else 'false'}, "
            f"idleRowShowsStart: {'true' if sample['defaults']['idleRowShowsStart'] else 'false'},\n"
            f"            clearStripSameInBothDirections: {'true' if sample['defaults']['clearStripSameInBothDirections'] else 'false'},\n"
            f"            lightGlassVibrancy: {'true' if sample['defaults']['lightGlassVibrancy'] else 'false'}, "
            f"cancelSymbolOffset: {repr(float(sample['defaults']['cancelSymbolOffset'])) if sample['defaults']['cancelSymbolOffset'] else '0'},\n"
            f"            rightToLeftRowFloorsToPixels: {'true' if sample['defaults']['rightToLeftRowFloorsToPixels'] else 'false'}, "
            f"textBaselineFromFontLine: {'true' if sample['defaults']['textBaselineFromFontLine'] else 'false'},\n"
            f"            tokenIconResampledWithLabel: {'true' if sample['defaults']['tokenIconResampledWithLabel'] else 'false'}),"
        )
    lines += [
        "    ]",
        "}",
        "",
        "extension ZTronSearchFieldBehavior {",
        "    /// What the UIKit reference does where the specification says \"recorded, never assumed\",",
        "    /// keyed by iOS major version.",
        "    static let sampled: [Int: ZTronSearchFieldBehavior] = [",
    ]
    for version in versions:
        behavior = samples[version]["behavior"]
        arguments = ", ".join(f"{field}: {str(bool(behavior[field])).lower()}" for field in BEHAVIOR_FIELDS)
        lines.append(f"        {version}: ZTronSearchFieldBehavior({arguments}),")
    newest = samples[versions[-1]]["behavior"]
    arguments = ", ".join(f"{field}: {str(bool(newest[field])).lower()}" for field in BEHAVIOR_FIELDS)
    lines += [
        "    ]",
        "",
        f"    /// The record of the newest sampled version, iOS {versions[-1]}.",
        f"    static let newestSampled = ZTronSearchFieldBehavior({arguments})",
        "}",
        "",
    ]
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--samples", default=str(ROOT / "ParityHost" / "Samples"))
    parser.add_argument("--check", action="store_true")
    arguments = parser.parse_args()

    try:
        samples = load_samples(pathlib.Path(arguments.samples))
        scale_samples = load_scale_samples(pathlib.Path(arguments.samples), samples)
    except SampleError as error:
        print(error, file=sys.stderr)
        return 2
    if not samples:
        print("no samples found in", arguments.samples, file=sys.stderr)
        return 2
    expected = {}
    catalog = ROOT / "Sources" / "ZTronSearchEngineUI" / "Resources" / "Colors.xcassets"
    for relative, contents in catalog_files(samples).items():
        expected[catalog / relative] = contents
    expected[ROOT / "Sources" / "ZTronSearchEngineUI" / "ZTronSearchFieldMetrics+Sampled.swift"] = metrics_source(samples, scale_samples)
    # Any other colorset (an unsuffixed one of an earlier generator, or one of a sample that was
    # removed) is drift: the product resolves only `<color>-<major>` names.
    unexpected = [path for path in catalog.rglob("Contents.json") if path not in expected] if catalog.exists() else []

    if arguments.check:
        stale = [str(path.relative_to(ROOT)) for path, contents in expected.items()
                 if not path.exists() or path.read_text() != contents]
        stale += [str(path.relative_to(ROOT)) + " (not generated)" for path in unexpected]
        for path in stale:
            print("drift:", path)
        return 1 if stale else 0

    for path in unexpected:
        path.unlink()
        if not any(path.parent.iterdir()):
            path.parent.rmdir()
    for path, contents in expected.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(contents)
    scales = ", ".join(f"{version} at {scale}x" for version, scale in sorted(scale_samples))
    print(f"wrote {len(expected)} files from samples of iOS {sorted(samples)}" + (f" and of {scales}" if scales else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main())
