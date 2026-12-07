// Draws the app icon and writes the PNG files of the AppIcon asset.
// Run from the repository root: swift scripts/make-icon.swift
import AppKit

let output = URL(filePath: "App/Backcloth/Assets.xcassets/AppIcon.appiconset")

/// Draws the icon on a 1024 × 1024 canvas. The body is 824 points wide, as the macOS icon grid specifies.
func drawIcon(in context: CGContext) {
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
    let space = CGColorSpace(name: CGColorSpace.displayP3)!

    func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(colorSpace: space, components: [
            CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255, alpha,
        ])!
    }

    // Shadow under the body.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: color(0x000000, 0.35))
    context.addPath(shape)
    context.setFillColor(color(0x1B1F4B))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(shape)
    context.clip()

    // Dusk sky.
    let sky = CGGradient(colorsSpace: space, colors: [color(0xFF9A6B), color(0xE0508F), color(0x5B3FB8), color(0x22266B)] as CFArray,
                         locations: [0, 0.3, 0.68, 1])!
    context.drawLinearGradient(sky, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // Sun.
    let sun = CGGradient(colorsSpace: space, colors: [color(0xFFF1C9), color(0xFFC57A, 0)] as CFArray, locations: [0.35, 1])!
    context.drawRadialGradient(sun, startCenter: CGPoint(x: 650, y: 640), startRadius: 0,
                               endCenter: CGPoint(x: 650, y: 640), endRadius: 190, options: [])

    // Folds of cloth, from back to front. Each fold is a wave across the body.
    let folds: [(base: CGFloat, amplitude: CGFloat, phase: CGFloat, top: UInt32, bottom: UInt32)] = [
        (560, 46, 0.2, 0x8A5BD6, 0x4B3A9E),
        (440, 58, 1.9, 0x5E49C4, 0x2D2C7E),
        (320, 52, 3.6, 0x3A3A9A, 0x1C1E56),
    ]
    for fold in folds {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 100, y: 100))
        for step in 0...64 {
            let x = 100 + 824 * CGFloat(step) / 64
            let t = CGFloat(step) / 64 * .pi * 2
            path.addLine(to: CGPoint(x: x, y: fold.base + fold.amplitude * sin(t * 1.15 + fold.phase)))
        }
        path.addLine(to: CGPoint(x: 924, y: 100))
        path.closeSubpath()

        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 8), blur: 24, color: color(0x0B0D2E, 0.45))
        context.addPath(path)
        context.setFillColor(color(fold.bottom))
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(path)
        context.clip()
        let gradient = CGGradient(colorsSpace: space, colors: [color(fold.top), color(fold.bottom)] as CFArray, locations: [0, 1])!
        context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: fold.base + fold.amplitude),
                                   end: CGPoint(x: 512, y: fold.base - 200), options: [.drawsAfterEndLocation])
        context.restoreGState()
    }

    // Light edge at the top of the body.
    context.addPath(shape)
    context.setStrokeColor(color(0xFFFFFF, 0.18))
    context.setLineWidth(4)
    context.strokePath()
    context.restoreGState()
}

let master = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                              samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                              bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: master)
drawIcon(in: NSGraphicsContext.current!.cgContext)
NSGraphicsContext.restoreGraphicsState()

var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: rep)!
        context.imageInterpolation = .high
        NSGraphicsContext.current = context
        master.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        try rep.representation(using: .png, properties: [:])!.write(to: output.appending(path: name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}

let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
let json = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try json.write(to: output.appending(path: "Contents.json"))
print("Wrote \(images.count) images to \(output.path)")
