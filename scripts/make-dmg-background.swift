// Draws the background of the disk image window: an arrow from the app to the Applications folder.
// Usage: swift scripts/make-dmg-background.swift <output folder>
// Writes background.png (1x) and background@2x.png (2x). The window is 640 × 400 points.
import AppKit

let folder = URL(filePath: CommandLine.arguments[1])
let size = CGSize(width: 640, height: 400)

func render(scale: CGFloat) throws -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!.cgContext

    // A light surface with a faint dusk tint, so the black Finder labels stay readable.
    let space = CGColorSpaceCreateDeviceRGB()
    let gradient = CGGradient(colorsSpace: space, colors: [
        CGColor(red: 1.0, green: 0.96, blue: 0.95, alpha: 1),
        CGColor(red: 0.93, green: 0.92, blue: 0.99, alpha: 1),
    ] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: size.width, y: 0), options: [])

    // The arrow between the two icons. The icon centers are at x 170 and 470, y 190 from the top.
    let y = size.height - 190
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 262, y: y))
    arrow.curve(to: NSPoint(x: 372, y: y), controlPoint1: NSPoint(x: 300, y: y + 22), controlPoint2: NSPoint(x: 336, y: y + 22))
    arrow.lineWidth = 5
    arrow.lineCapStyle = .round
    let ink = NSColor(red: 0.58, green: 0.50, blue: 0.86, alpha: 1)
    ink.setStroke()
    arrow.stroke()
    let head = NSBezierPath()
    head.move(to: NSPoint(x: 356, y: y + 15))
    head.line(to: NSPoint(x: 374, y: y))
    head.line(to: NSPoint(x: 354, y: y - 9))
    head.lineWidth = 5
    head.lineCapStyle = .round
    head.lineJoinStyle = .round
    head.stroke()

    let text = "Drag Backcloth to Applications to install it"
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 14, weight: .medium),
        .foregroundColor: NSColor(white: 0.25, alpha: 0.85),
    ]
    let textSize = text.size(withAttributes: attributes)
    text.draw(at: NSPoint(x: (size.width - textSize.width) / 2, y: 70), withAttributes: attributes)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try render(scale: 1).write(to: folder.appending(path: "background.png"))
try render(scale: 2).write(to: folder.appending(path: "background@2x.png"))
