import AppKit

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
func draw(size: Int, name: String) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let canvas = context.cgContext
    canvas.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    let base = NSBezierPath(roundedRect: NSRect(x: 82,y: 82,width: 860,height: 860), xRadius: 198, yRadius: 198)
    canvas.saveGState()
    canvas.setShadow(offset: CGSize(width: 0,height: -15), blur: 25, color: NSColor.black.withAlphaComponent(0.34).cgColor)
    NSColor.black.setFill()
    base.fill()
    canvas.restoreGState()
    NSGradient(starting: NSColor(srgbRed: 0.055,green: 0.105,blue: 0.15,alpha: 1),
               ending: NSColor(srgbRed: 0.10,green: 0.26,blue: 0.30,alpha: 1))!.draw(in: base,angle: 70)
    let mint = NSColor(srgbRed: 0.46,green: 0.98,blue: 0.80,alpha: 1)
    for (index, height) in [180,330,515,375,245].enumerated() {
        (index == 4 ? NSColor(srgbRed: 1,green: 0.64,blue: 0.32,alpha: 1) : mint.withAlphaComponent(index == 0 ? 0.50 : 1)).setFill()
        NSBezierPath(roundedRect: NSRect(x: 209 + 129 * index,y: 260,width: 90,height: height),
                     xRadius: 45,yRadius: 45).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name))
}
for size in [16, 32, 128, 256, 512] {
    try draw(size: size, name: "icon_\(size)x\(size).png")
    try draw(size: size * 2, name: "icon_\(size)x\(size)@2x.png")
}
