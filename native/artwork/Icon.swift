// swift native/artwork/Icon.swift /tmp/HeyJarvis.iconset
// iconutil -c icns /tmp/HeyJarvis.iconset -o native/settings/HeyJarvis.icns
import AppKit

func rgb(_ value: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(value >> 16) / 255, green: CGFloat(value >> 8 & 255) / 255,
            blue: CGFloat(value & 255) / 255, alpha: 1)
}

func drawIcon(pixels: Int) {
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                            xRadius: 188, yRadius: 188)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowOffset = NSSize(width: 0, height: -CGFloat(pixels) * 0.014)
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowBlurRadius = CGFloat(pixels) * 0.022
    shadow.set()
    rgb(0x2723A5).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [rgb(0x607CFF), rgb(0x4943EC), rgb(0x251793)])!
        .draw(in: tile, angle: -58)
    if pixels >= 64 {
        NSGraphicsContext.saveGraphicsState()
        tile.addClip()
        NSColor.white.withAlphaComponent(0.23).setStroke()
        tile.lineWidth = 8
        tile.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }

    // The receiver is drawn in top-left coordinates on the 1024-point master.
    func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: 1024 - y) }
    let receiver = NSBezierPath()
    func curve(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ x: CGFloat, _ y: CGFloat) {
        receiver.curve(to: p(x, y), controlPoint1: p(a, b), controlPoint2: p(c, d))
    }
    receiver.move(to: p(304, 263))
    curve(332, 242, 360, 246, 379, 275)
    receiver.line(to: p(449, 384))
    curve(464, 407, 460, 429, 441, 448)
    receiver.line(to: p(404, 484))
    curve(397, 491, 396, 500, 402, 510)
    curve(427, 553, 471, 597, 514, 622)
    curve(524, 628, 533, 627, 540, 620)
    receiver.line(to: p(576, 583))
    curve(595, 564, 617, 560, 640, 575)
    receiver.line(to: p(749, 645))
    curve(778, 664, 782, 692, 761, 720)
    curve(733, 758, 703, 785, 651, 780)
    curve(492, 764, 260, 532, 244, 373)
    curve(239, 321, 266, 291, 304, 263)
    receiver.close()
    NSGradient(starting: .white, ending: rgb(0xE5ECFF))!.draw(in: receiver, angle: -90)

    // Wider gaps keep the three strokes separate at small Dock sizes.
    let small = pixels <= 32
    let width: CGFloat = small ? 59 : 54
    let gap: CGFloat = small ? 99 : 91
    rgb(0x72FFDF).setFill()
    for (i, height) in [CGFloat(122), 262, 174].enumerated() {
        let x = 657 + CGFloat(i - 1) * gap
        let bounds = NSRect(x: x - width / 2, y: 634 - height / 2, width: width, height: height)
        NSBezierPath(roundedRect: bounds, xRadius: width / 2, yRadius: width / 2).fill()
    }
}

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let n = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
        drawIcon(pixels: n)
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
    }
}
