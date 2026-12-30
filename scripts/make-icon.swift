import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let tile = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
    NSGradient(starting: NSColor(white: 0.17, alpha: 1), ending: NSColor(white: 0.04, alpha: 1))!
        .draw(in: NSBezierPath(roundedRect: tile, xRadius: s * 0.18, yRadius: s * 0.18), angle: -90)
    let heights: [CGFloat] = [0.16, 0.32, 0.46, 0.26, 0.12]
    for (i, h) in heights.enumerated() {
        let w = s * 0.066
        let x = s * 0.5 + (CGFloat(i) - 2) * s * 0.11 - w / 2
        (i == 2 ? NSColor.systemRed : NSColor.white).setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: s * (0.5 - h / 2), width: w, height: s * h),
                     xRadius: w / 2, yRadius: w / 2).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
