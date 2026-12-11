// Draws the background of the Sweep disk image window (660 × 460 pt): a title, faint radar
// rings behind the app, a gradient arrow, a drop target around Applications and a note on
// opening Sweep the first time, since it isn't notarized.
// Icon centres must match scripts/dmg-settings.py.
//
// Finder draws file names in black on any picture background, even in Dark Mode. So the
// window shows no names: each label falls into the soft shadow under its icon, dark enough
// to hide black text. Selected items still get Finder's highlighted name. Everything that matters sits in the top 424 pt,
// which stays visible when Finder also shows its tab bar.
//
//   swift scripts/DMGBackground.swift <out.png> <scale>
import AppKit
import CoreText

let args = CommandLine.arguments
let out = args[1]
let scale = CGFloat(Double(args[2]) ?? 1)
let W: CGFloat = 660, H: CGFloat = 460
let app = CGPoint(x: 170, y: 210), apps = CGPoint(x: 490, y: 210)

// Fonts from Resources/Fonts, set on the variable `wght` axis like the app does.
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
for name in ["SpaceGrotesk.ttf", "Inter.ttf"] {
    CTFontManagerRegisterFontsForURL(root.appendingPathComponent("Resources/Fonts/\(name)") as CFURL, .process, nil)
}
func font(_ family: String, _ size: CGFloat, _ weight: Int) -> NSFont {
    let attrs: [CFString: Any] = [kCTFontFamilyNameAttribute: family, kCTFontVariationAttribute: [0x7767_6874: weight]]
    return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithAttributes(attrs as CFDictionary), size, nil) as NSFont
}
func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
let mint = color(0x4FE3C1), violet = color(0x8B7CFF)

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: W, height: H)
NSGraphicsContext.saveGraphicsState()
let gc = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = gc
let ctx = gc.cgContext
// Top-left origin, in points.
ctx.translateBy(x: 0, y: H)
ctx.scaleBy(x: 1, y: -1)
let flipped = NSGraphicsContext(cgContext: ctx, flipped: true)
NSGraphicsContext.current = flipped

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func gradient(_ colors: [NSColor], _ locations: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors.map(\.cgColor) as CFArray, locations: locations)!
}
func circle(_ c: CGPoint, _ r: CGFloat) -> CGRect { CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2) }

// Ground: the app's panel gradient, with a mint glow behind Sweep and a violet one behind Applications.
ctx.setFillColor(color(0x0B0C12).cgColor)
ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
ctx.drawRadialGradient(gradient([color(0x171A33), color(0x0B0C12, 0)], [0, 1]),
                       startCenter: CGPoint(x: W / 2, y: 150), startRadius: 0,
                       endCenter: CGPoint(x: W / 2, y: 150), endRadius: 380, options: [])
ctx.drawRadialGradient(gradient([color(0x4FE3C1, 0.16), color(0x4FE3C1, 0)], [0, 1]),
                       startCenter: app, startRadius: 0, endCenter: app, endRadius: 130, options: [])
ctx.drawRadialGradient(gradient([color(0x8B7CFF, 0.13), color(0x8B7CFF, 0)], [0, 1]),
                       startCenter: apps, startRadius: 0, endCenter: apps, endRadius: 130, options: [])

// Radar rings and crosshair behind the app, fading out towards the edge.
for (r, a) in [(88.0, 0.9), (108.0, 0.6), (126.0, 0.35)] {
    ctx.setStrokeColor(color(0x252A40, a).cgColor)
    ctx.setLineWidth(1)
    ctx.strokeEllipse(in: circle(app, r))
}
ctx.setStrokeColor(color(0x1C2033, 0.8).cgColor)
ctx.move(to: CGPoint(x: app.x, y: app.y - 126)); ctx.addLine(to: CGPoint(x: app.x, y: app.y - 88))
ctx.move(to: CGPoint(x: app.x - 126, y: app.y)); ctx.addLine(to: CGPoint(x: app.x - 88, y: app.y))
ctx.strokePath()
for (dx, dy, r, c) in [(-60.0, -68.0, 3.0, violet), (70, 56, 2.5, mint), (-78, 50, 3.5, color(0xF5B44C)), (56, -80, 2.5, color(0x5AB8FF))] {
    ctx.setFillColor(c.withAlphaComponent(0.55).cgColor)
    ctx.fillEllipse(in: circle(CGPoint(x: app.x + dx, y: app.y + dy), r))
}

// Drop target around Applications.
let target = CGRect(x: apps.x - 82, y: apps.y - 82, width: 164, height: 190)
ctx.setFillColor(color(0x141722, 0.55).cgColor)
ctx.addPath(CGPath(roundedRect: target, cornerWidth: 26, cornerHeight: 26, transform: nil))
ctx.fillPath()
ctx.setStrokeColor(color(0x8B7CFF, 0.45).cgColor)
ctx.setLineWidth(1.5)
ctx.setLineDash(phase: 0, lengths: [6, 6])
ctx.addPath(CGPath(roundedRect: target, cornerWidth: 26, cornerHeight: 26, transform: nil))
ctx.strokePath()
ctx.setLineDash(phase: 0, lengths: [])

// A soft shadow under each icon. Finder centres its own label 83 pt below the icon centre,
// in black, so the middle of the shadow is dark enough to swallow it.
for c in [app, apps] {
    ctx.saveGState()
    ctx.translateBy(x: c.x, y: c.y + 83)
    ctx.scaleBy(x: 4.4, y: 1)
    ctx.drawRadialGradient(gradient([color(0x000000), color(0x000000), color(0x000000, 0)], [0, 0.5, 1]),
                           startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 22, options: [])
    ctx.restoreGState()
}

// Arrow: a dotted mint → violet shaft and a solid chevron head.
let a0 = CGPoint(x: 262, y: app.y), a1 = CGPoint(x: 394, y: app.y)
ctx.saveGState()
ctx.setLineWidth(3)
ctx.setLineCap(.round)
ctx.setLineDash(phase: 0, lengths: [0.1, 9])
ctx.move(to: a0); ctx.addLine(to: CGPoint(x: a1.x - 12, y: a1.y))
ctx.replacePathWithStrokedPath()
ctx.clip()
ctx.drawLinearGradient(gradient([mint, violet], [0, 1]), start: a0, end: a1, options: [])
ctx.restoreGState()
ctx.saveGState()
ctx.setLineWidth(3)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.move(to: CGPoint(x: a1.x - 13, y: a1.y - 11)); ctx.addLine(to: a1); ctx.addLine(to: CGPoint(x: a1.x - 13, y: a1.y + 11))
ctx.setStrokeColor(violet.cgColor)
ctx.strokePath()
ctx.restoreGState()

// Text.
func draw(_ s: String, _ f: NSFont, _ c: NSColor, centerX: CGFloat, top: CGFloat, kern: CGFloat = 0) {
    let attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: c, .kern: kern]
    let size = (s as NSString).size(withAttributes: attrs)
    (s as NSString).draw(at: CGPoint(x: centerX - size.width / 2, y: top), withAttributes: attrs)
}
draw("Drag Sweep into Applications", font("Space Grotesk", 22, 600), color(0xE8EAF2), centerX: W / 2, top: 34, kern: -0.3)
draw("Then open it from your Applications folder.", font("Inter", 12.5, 400), color(0x8B90A5), centerX: W / 2, top: 66)

// First launch: macOS stops apps that Apple hasn't notarized until they're allowed once.
// Drawn like the app's own notices: a tinted panel, a symbol and two lines.
let amber = color(0xF5B44C)
let note = CGRect(x: 104, y: 328, width: 452, height: 52)
let notePath = CGPath(roundedRect: note, cornerWidth: 12, cornerHeight: 12, transform: nil)
ctx.setFillColor(color(0xF5B44C, 0.07).cgColor)
ctx.addPath(notePath); ctx.fillPath()
ctx.setStrokeColor(color(0xF5B44C, 0.28).cgColor)
ctx.setLineWidth(1)
ctx.addPath(notePath); ctx.strokePath()
if let symbol = NSImage(systemSymbolName: "lock.shield", accessibilityDescription: nil)?
    .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 17, weight: .medium)
        .applying(NSImage.SymbolConfiguration(paletteColors: [amber]))) {
    let s = symbol.size
    symbol.draw(in: CGRect(x: note.minX + 26 - s.width / 2, y: note.midY - s.height / 2, width: s.width, height: s.height),
                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
}
func line(_ s: String, _ f: NSFont, _ c: NSColor, x: CGFloat, top: CGFloat) {
    (s as NSString).draw(at: CGPoint(x: x, y: top), withAttributes: [.font: f, .foregroundColor: c])
}
line("First launch: macOS says it can't verify Sweep.", font("Inter", 12, 600), color(0xE8EAF2), x: note.minX + 48, top: note.minY + 9)
line("Click Done, then System Settings › Privacy & Security › Open Anyway.", font("Inter", 11.5, 400),
     color(0xA3A8BC), x: note.minX + 48, top: note.minY + 27)

draw("Nothing is deleted without your OK  ·  Free and open source, GPL-3.0",
     font("Inter", 11, 400), color(0x6F7590), centerX: W / 2, top: 398)

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
