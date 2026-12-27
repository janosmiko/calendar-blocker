// Draws the app icon. Run it with `make icon`.
import AppKit

let folder = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: height), xRadius: radius, yRadius: radius)
}

func shadow(_ blur: CGFloat, _ y: CGFloat, _ alpha: CGFloat, scale: CGFloat, _ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = blur * scale
    shadow.shadowOffset = NSSize(width: 0, height: -y * scale)
    shadow.shadowColor = color(0x0B0E1A, alpha)
    shadow.set()
    draw()
    NSGraphicsContext.restoreGraphicsState()
}

/// One event at the same time in three calendars: the original with its details, and two locked copies.
func draw(scale: CGFloat, isSmall: Bool) {
    let tile = box(100, 100, 824, 824, 186)
    shadow(24, 10, 0.35, scale: scale) { color(0x2B3563).setFill(); tile.fill() }
    NSGradient(starting: color(0x6F95F5), ending: color(0x2F3F86))?.draw(in: tile, angle: -90)

    let columns: [(x: CGFloat, top: CGFloat, bottom: CGFloat)] = [(196, 800, 224), (418, 800, 224), (640, 800, 224)]
    for column in columns {
        color(0xFFFFFF, 0.16).setFill()
        box(column.x, column.bottom, 188, column.top - column.bottom, 44).fill()
        color(0xFFFFFF, isSmall ? 0.55 : 0.8).setFill()
        box(column.x + 52, 716, 84, 32, 16).fill()
    }
    for (index, column) in columns.enumerated() {
        let event = box(column.x, 356, 188, 280, 40)
        shadow(18, 8, 0.3, scale: scale) { color(index == 0 ? 0xFFFFFF : 0x1B2142).setFill(); event.fill() }
        if index == 0 {
            guard !isSmall else { continue }
            color(0x4B69C9).setFill()
            for (y, width) in [(560, 116), (508, 84), (456, 100)] as [(CGFloat, CGFloat)] { box(column.x + 36, y, width, 28, 14).fill() }
        } else {
            let middle = column.x + 94
            color(0xFFC777).set()
            let shackle = NSBezierPath()
            shackle.lineWidth = isSmall ? 26 : 20
            shackle.move(to: NSPoint(x: middle - 30, y: 500))
            shackle.line(to: NSPoint(x: middle - 30, y: 526))
            shackle.appendArc(withCenter: NSPoint(x: middle, y: 526), radius: 30, startAngle: 180, endAngle: 0, clockwise: true)
            shackle.line(to: NSPoint(x: middle + 30, y: 500))
            shackle.stroke()
            box(middle - 52, 420, 104, 86, 20).fill()
        }
    }
}

for points in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let size = points * factor
        guard let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                           bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: image)
        else { fatalError("Could not create an image of \(size) pixels") }
        NSGraphicsContext.current = context
        let scale = CGFloat(size) / 1024
        context.cgContext.scaleBy(x: scale, y: scale)
        draw(scale: scale, isSmall: size <= 64)
        guard let data = image.representation(using: .png, properties: [:]) else { fatalError("Could not save the image") }
        try data.write(to: folder.appending(path: "icon_\(points)x\(points)\(factor == 2 ? "@2x" : "").png"))
    }
}
