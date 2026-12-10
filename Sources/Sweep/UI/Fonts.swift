import AppKit
import CoreText
import SwiftUI

/// Bundled fonts from the design: Inter for text, Space Grotesk for numbers and headings.
/// Both are variable fonts, so weights are set on the `wght` axis for exact values.
enum Fonts {
    private static var cache: [String: Font] = [:]
    private static let lock = NSLock()
    private static var registered: Set<String> = []

    static func register() {
        let dirs = [Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
                    // `swift run` from the repo: fonts sit next to the sources.
                    URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../Resources/Fonts").standardized]
        for dir in dirs.compactMap({ $0 }) {
            guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for url in files where url.pathExtension == "ttf" {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                if let descs = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor], let d = descs.first {
                    registered.insert(CTFontCopyFamilyName(CTFontCreateWithFontDescriptor(d, 12, nil)) as String)
                }
            }
            if !registered.isEmpty { break }
        }
    }

    static func font(_ family: String, _ size: CGFloat, _ weight: Font.Weight, fallback: Font.Design) -> Font {
        let key = "\(family)|\(size)|\(weight)"
        lock.lock(); defer { lock.unlock() }
        if let f = cache[key] { return f }
        let result: Font
        if registered.contains(family) {
            let wghtTag = 0x7767_6874 // 'wght'
            let attrs: [CFString: Any] = [
                kCTFontFamilyNameAttribute: family,
                kCTFontVariationAttribute: [wghtTag: value(weight)]
            ]
            let ct = CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithAttributes(attrs as CFDictionary), size, nil)
            result = Font(ct)
        } else {
            result = .system(size: size, weight: weight, design: fallback)
        }
        cache[key] = result
        return result
    }

    private static func value(_ w: Font.Weight) -> CGFloat {
        switch w {
        case .ultraLight: 200
        case .thin: 100
        case .light: 300
        case .medium: 500
        case .semibold: 600
        case .bold: 700
        case .heavy: 800
        case .black: 900
        default: 400
        }
    }
}
