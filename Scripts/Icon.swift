import AppKit

let dir = URL(fileURLWithPath: CommandLine.arguments[1])

private func color(_ rgb: Int, _ opacity: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: opacity)
}

// Continuous corners leave room for the system's icon shadow.
private func tile() -> NSBezierPath {
    let shape = NSBezierPath()
    shape.move(to: NSPoint(x: 512, y: 100))
    for quarter in 0..<4 {
        func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            switch quarter {
            case 0: return NSPoint(x: x, y: y)
            case 1: return NSPoint(x: 1024-y, y: x)
            case 2: return NSPoint(x: 1024-x, y: 1024-y)
            default: return NSPoint(x: y, y: 1024-x)
            }
        }
        shape.line(to: point(642, 100))
        shape.curve(to: point(924, 382), controlPoint1: point(866, 100), controlPoint2: point(924, 158))
        shape.line(to: point(924, 512))
    }
    shape.close()
    return shape
}

private func draw(size: Int, name: String) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    defer { NSGraphicsContext.restoreGraphicsState() }
    let canvas = context.cgContext
    let scale = CGFloat(size) / 1024
    canvas.scaleBy(x: scale, y: scale)
    let base = tile()

    canvas.saveGState()
    canvas.setShadow(offset: CGSize(width: 0, height: -14 * scale), blur: 24 * scale,
                     color: color(0x071032, 0.35).cgColor)
    color(0x152285).setFill()
    base.fill()
    canvas.restoreGState()

    base.addClip()
    NSGradient(colors: [color(0x13bcff), color(0x2164fc), color(0x3932e1), color(0x25178f)])!
        .draw(in: base, angle: -54)

    func glow(_ rgb: Int, x: CGFloat, y: CGFloat, radius: CGFloat, alpha: CGFloat) {
        let center = NSPoint(x: x, y: y)
        NSGradient(starting: color(rgb, alpha), ending: color(rgb, 0))!
            .draw(fromCenter: center, radius: 0, toCenter: center, radius: radius, options: [])
    }
    glow(0x4dfae7, x: 170, y: 885, radius: 475, alpha: 0.70)
    glow(0x9965ff, x: 895, y: 265, radius: 418, alpha: 0.60)

    // The pulse is the same motif as the dashboard mark. Keep it open at 16 pt.
    let pulse = NSBezierPath()
    pulse.move(to: NSPoint(x: 229, y: 465))
    pulse.line(to: NSPoint(x: 342, y: 465))
    pulse.line(to: NSPoint(x: 431, y: 715))
    pulse.line(to: NSPoint(x: 565, y: 309))
    pulse.line(to: NSPoint(x: 656, y: 549))
    pulse.line(to: NSPoint(x: 752, y: 549))
    pulse.lineJoinStyle = .round
    pulse.lineCapStyle = .round
    pulse.lineWidth = size <= 32 ? 96 : 81

    let wash = NSBezierPath()
    wash.append(pulse)
    wash.curve(to: NSPoint(x: 1000, y: 705), controlPoint1: NSPoint(x: 850, y: 549),
               controlPoint2: NSPoint(x: 901, y: 682))
    wash.line(to: NSPoint(x: 1000, y: 100))
    wash.line(to: NSPoint(x: 24, y: 100))
    wash.line(to: NSPoint(x: 24, y: 347))
    wash.curve(to: NSPoint(x: 229, y: 465), controlPoint1: NSPoint(x: 98, y: 398),
               controlPoint2: NSPoint(x: 158, y: 465))
    wash.close()
    NSGradient(starting: color(0x85faff, 0), ending: color(0x85faff, 0.42))!.draw(in: wash, angle: 90)

    canvas.saveGState()
    canvas.setShadow(offset: CGSize(width: 0, height: -16 * scale), blur: 25 * scale,
                     color: color(0x13136f, 0.46).cgColor)
    NSColor.white.setStroke()
    pulse.stroke()
    canvas.restoreGState()

    let radius: CGFloat = size <= 32 ? 81 : 71
    let dot = NSBezierPath(ovalIn: NSRect(x: 760-radius, y: 549-radius, width: radius*2, height: radius*2))
    glow(0x02ffbc, x: 760, y: 549, radius: 154, alpha: 0.44)
    NSGradient(starting: color(0xb5fff1), ending: color(0x12f2a7))!.draw(in: dot, angle: -75)
    color(0xffffff, 0.45).setStroke()
    dot.lineWidth = 4
    dot.stroke()
    base.lineWidth = 13
    color(0xffffff, 0.24).setStroke()
    base.stroke()
    try rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name))
}

for size in [16, 32, 128, 256, 512] {
    try draw(size: size, name: "icon_\(size)x\(size).png")
    try draw(size: size * 2, name: "icon_\(size)x\(size)@2x.png")
}
