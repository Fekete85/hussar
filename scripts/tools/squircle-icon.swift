// Masks full-bleed artwork into a macOS (Big Sur+) app icon: 1024 canvas, 824 pt squircle body
// centered, subtle drop shadow and a fine inner edge highlight.
// Usage: squircle-icon <input.png> <output-1024.png>
import AppKit

let args = CommandLine.arguments
guard args.count == 3, let art = NSImage(contentsOfFile: args[1]) else {
    FileHandle.standardError.write("usage: squircle-icon <in> <out>\n".data(using: .utf8)!); exit(2)
}
let canvas: CGFloat = 1024, body: CGFloat = 824
let origin = (canvas - body) / 2
let rect = CGRect(x: origin, y: origin + 10, width: body, height: body)

/// Superellipse (n = 5) approximating Apple's continuous-corner icon shape.
func squircle(in r: CGRect, n: CGFloat = 5) -> CGPath {
    let path = CGMutablePath()
    let a = r.width / 2, b = r.height / 2, cx = r.midX, cy = r.midY
    let steps = 720
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = cx + a * copysign(pow(abs(c), 2 / n), c)
        let y = cy + b * copysign(pow(abs(s), 2 / n), s)
        if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
    }
    path.closeSubpath()
    return path
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(canvas), pixelsHigh: Int(canvas), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx
let cg = ctx.cgContext
cg.clear(CGRect(x: 0, y: 0, width: canvas, height: canvas))
let shape = squircle(in: rect)
// Drop shadow
cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -10), blur: 22, color: NSColor.black.withAlphaComponent(0.32).cgColor)
cg.addPath(shape)
cg.setFillColor(NSColor.black.cgColor)
cg.fillPath()
cg.restoreGState()
// Artwork clipped to the squircle (aspect fill)
cg.saveGState()
cg.addPath(shape)
cg.clip()
let s = art.size
let scale = max(rect.width / s.width, rect.height / s.height)
let w = s.width * scale, h = s.height * scale
art.draw(in: NSRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h))
// Top sheen
let gradient = NSGradient(colors: [NSColor.white.withAlphaComponent(0.10), NSColor.white.withAlphaComponent(0.0)])!
gradient.draw(in: NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2), angle: -90)
cg.restoreGState()
// Hairline edge
cg.addPath(squircle(in: rect.insetBy(dx: 0.75, dy: 0.75)))
cg.setStrokeColor(NSColor.white.withAlphaComponent(0.16).cgColor)
cg.setLineWidth(1.5)
cg.strokePath()
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
