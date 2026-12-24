import Foundation
import SwiftUI

/// The advance of a run of text as CoreText sets it, not rounded: where UIKit's text layout
/// puts what follows the text, where SwiftUI's layout makes a text as wide as its advance
/// rounded up to whole pixels. (CoreText comes with SwiftUI: the product imports nothing
/// beyond SwiftUI, Foundation and Combine.)
enum ZTronTextAdvance {
    /// The ascender and the line height (ascender, descender and leading) of the system font at
    /// `size`, as CoreText gives them, not rounded: on iOS 17 and 18 SF's 1950 and 2444 of 2048
    /// units, 16.19 and 20.29 pt at 17 pt. The font's own line, whatever the language: the
    /// taller line a text style takes under some languages is not in it.
    static func line(size: CGFloat) -> (ascender: CGFloat, height: CGFloat)? {
        guard size > 0 else { return nil }
        let font = CTFontCreateUIFontForLanguage(.system, size, nil)
        guard let font else { return nil }
        let ascent = CTFontGetAscent(font)
        return (ascent, ascent + CTFontGetDescent(font) + CTFontGetLeading(font))
    }

    /// The ascender and the line height (ascender and descender: UIKit's `lineHeight`) of the
    /// body text style's font at `size`, for the content size in place `contentSizePlace` of
    /// the twelve (extra small 0, large 3, AX5 11), as CoreText gives them, not rounded. It is
    /// the line UIKit's text and labels stand on, which the user's preferred language makes
    /// taller than the system font's: under Arabic 16.89 and 22.29 pt at the large size, where
    /// the system font has 16.19 and 20.29.
    ///
    /// The descriptor is the one UIKit's `UIFont.preferredFont(forTextStyle: .body)` carries,
    /// written with the raw values of its attributes, since the product imports no UIKit: the
    /// text style (`UIFontDescriptor.AttributeName.textStyle` and `UIFont.TextStyle.body`,
    /// both public in UIKit) and the content size as a number, an attribute UIKit sets and
    /// names nowhere. On 17.5, under Arabic and under English, the font made here has UIKit's
    /// ascender and descender to the fourth decimal at all twelve content sizes; without the
    /// number CoreText scales the large size's line, which is UIKit's at the large size only
    /// (section 14.6 of the parity host's MEASUREMENTS.md). A caller that has another measure
    /// of the line checks this one against it (`ZTronSearchField.languageLine`).
    static func bodyStyleLine(size: CGFloat, contentSizePlace: Int) -> (ascender: CGFloat, height: CGFloat)? {
        guard size > 0 else { return nil }
        let attributes: [String: Any] = [
            "NSCTFontUIUsageAttribute": "UICTFontTextStyleBody",
            "NSCTFontSizeCategoryAttribute": contentSizePlace,
        ]
        let font = CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithAttributes(attributes as CFDictionary), size, nil)
        let ascent = CTFontGetAscent(font)
        let height = ascent + CTFontGetDescent(font)
        guard ascent > 0, height > ascent else { return nil }
        return (ascent, height)
    }

    /// The advance of `text` in the system font at `size` and `weight`; `nil` for a weight
    /// that has no CoreText counterpart here.
    static func width(of text: String, size: CGFloat, weight: Font.Weight) -> CGFloat? {
        guard !text.isEmpty, let traitWeight = coreTextWeight(weight),
              var font = CTFontCreateUIFontForLanguage(.system, size, nil) else { return nil }
        if traitWeight != 0 {
            let traits = [kCTFontWeightTrait: traitWeight] as CFDictionary
            let descriptor = CTFontDescriptorCreateCopyWithAttributes(
                CTFontCopyFontDescriptor(font), [kCTFontTraitsAttribute: traits] as CFDictionary
            )
            font = CTFontCreateWithFontDescriptor(descriptor, size, nil)
        }
        let attributed = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        let line = CTLineCreateWithAttributedString(attributed)
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    /// The value of `kCTFontWeightTrait` for a SwiftUI weight (the values of the system's
    /// font weights).
    static func coreTextWeight(_ weight: Font.Weight) -> CGFloat? {
        switch weight {
        case .ultraLight: return -0.8
        case .thin: return -0.6
        case .light: return -0.4
        case .regular: return 0
        case .medium: return 0.23
        case .semibold: return 0.3
        case .bold: return 0.4
        case .heavy: return 0.56
        case .black: return 0.62
        default: return nil
        }
    }
}
