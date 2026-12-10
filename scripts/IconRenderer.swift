// Draws the Sweep app icon: dark squircle, mint → violet ring with a gap, glowing core.
import AppKit

let args = CommandLine.arguments
let out = args[1]
let size = CGFloat(Double(args[2]) ?? 1024)

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

let mint = CGColor(red: 0.31, green: 0.89, blue: 0.76, alpha: 1)
let violet = CGColor(red: 0.55, green: 0.49, blue: 1.0, alpha: 1)
let rgb = CGColorSpaceCreateDeviceRGB()

// Background squircle (macOS icon grid: 824/1024 body).
let inset = size * 0.0977
let body = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
let path = CGPath(roundedRect: body, cornerWidth: body.width * 0.225, cornerHeight: body.width * 0.225, transform: nil)
ctx.saveGState()
ctx.addPath(path)
ctx.clip()
let bg = CGGradient(colorsSpace: rgb, colors: [
    CGColor(red: 0.11, green: 0.09, blue: 0.22, alpha: 1),
    CGColor(red: 0.04, green: 0.05, blue: 0.07, alpha: 1)
] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(bg, startCenter: CGPoint(x: size / 2, y: size * 0.62), startRadius: 0,
                       endCenter: CGPoint(x: size / 2, y: size / 2), endRadius: size * 0.6, options: [.drawsAfterEndLocation])

let c = CGPoint(x: size / 2, y: size / 2)

// Soft glow.
ctx.setShadow(offset: .zero, blur: size * 0.08, color: CGColor(red: 0.55, green: 0.49, blue: 1, alpha: 0.7))
ctx.setFillColor(CGColor(red: 0.55, green: 0.49, blue: 1, alpha: 0.35))
ctx.fillEllipse(in: CGRect(x: c.x - size * 0.13, y: c.y - size * 0.13, width: size * 0.26, height: size * 0.26))
ctx.setShadow(offset: .zero, blur: 0, color: nil)

// Ring with a gradient stroke and a gap.
let r = size * 0.27
ctx.saveGState()
ctx.setLineWidth(size * 0.065)
ctx.setLineCap(.round)
ctx.addArc(center: c, radius: r, startAngle: .pi * 0.35, endAngle: .pi * 2.05, clockwise: false)
ctx.replacePathWithStrokedPath()
ctx.clip()
let ring = CGGradient(colorsSpace: rgb, colors: [mint, violet] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(ring, start: CGPoint(x: c.x - r, y: c.y + r), end: CGPoint(x: c.x + r, y: c.y - r), options: [])
ctx.restoreGState()

// Core.
let core = CGGradient(colorsSpace: rgb, colors: [
    CGColor(red: 0.85, green: 1, blue: 0.95, alpha: 1), mint, violet
] as CFArray, locations: [0, 0.45, 1])!
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: c.x - size * 0.085, y: c.y - size * 0.085, width: size * 0.17, height: size * 0.17))
ctx.clip()
ctx.drawRadialGradient(core, startCenter: CGPoint(x: c.x - size * 0.02, y: c.y + size * 0.03), startRadius: 0,
                       endCenter: c, endRadius: size * 0.09, options: [.drawsAfterEndLocation])
ctx.restoreGState()

// Orbiting dot.
ctx.setFillColor(mint)
let a = CGFloat.pi * 0.2
ctx.fillEllipse(in: CGRect(x: c.x + cos(a) * r - size * 0.022, y: c.y + sin(a) * r - size * 0.022, width: size * 0.044, height: size * 0.044))
ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
