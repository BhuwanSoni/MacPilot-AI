import AppKit
import Foundation

let output = CommandLine.arguments.dropFirst().first ?? "Resources/AppIcon.png"
let side = 1024
guard let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: side,
    pixelsHigh: side,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else { fatalError("Unable to create icon bitmap") }

NSGraphicsContext.saveGraphicsState()
guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { fatalError("Unable to create graphics context") }
NSGraphicsContext.current = context
context.imageInterpolation = .high

let canvas = NSRect(x: 0, y: 0, width: side, height: side)
NSColor.clear.setFill()
canvas.fill()

let outer = NSBezierPath(roundedRect: NSRect(x: 56, y: 56, width: 912, height: 912), xRadius: 210, yRadius: 210)
let gradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.22, green: 0.36, blue: 1.0, alpha: 1),
    NSColor(calibratedRed: 0.35, green: 0.20, blue: 0.86, alpha: 1),
    NSColor(calibratedRed: 0.08, green: 0.60, blue: 0.90, alpha: 1)
])!
gradient.draw(in: outer, angle: -48)

NSColor.white.withAlphaComponent(0.13).setStroke()
outer.lineWidth = 10
outer.stroke()

let glow = NSBezierPath(ovalIn: NSRect(x: 155, y: 500, width: 700, height: 370))
NSColor.white.withAlphaComponent(0.08).setFill()
glow.fill()

let plane = NSBezierPath()
plane.move(to: NSPoint(x: 225, y: 520))
plane.line(to: NSPoint(x: 800, y: 755))
plane.line(to: NSPoint(x: 600, y: 260))
plane.line(to: NSPoint(x: 515, y: 465))
plane.close()
NSColor.white.withAlphaComponent(0.96).setFill()
plane.fill()

let fold = NSBezierPath()
fold.move(to: NSPoint(x: 515, y: 465))
fold.line(to: NSPoint(x: 800, y: 755))
fold.line(to: NSPoint(x: 548, y: 490))
fold.close()
NSColor(calibratedWhite: 0.82, alpha: 0.82).setFill()
fold.fill()

context.flushGraphics()
NSGraphicsContext.restoreGraphicsState()

guard let data = bitmap.representation(using: .png, properties: [:]) else { fatalError("Unable to encode icon") }
try data.write(to: URL(fileURLWithPath: output), options: .atomic)
print("Generated \(output)")
