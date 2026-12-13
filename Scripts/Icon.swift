import AppKit

func color(_ rgb: Int, _ alpha: Double = 1) -> NSColor {
    .init(
        srgbRed: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
        blue: Double(rgb & 255) / 255, alpha: alpha)
}
for side in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let n = side * scale
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        let g = ctx.cgContext
        g.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
        let box = NSBezierPath(
            roundedRect: .init(x: 100, y: 100, width: 824, height: 824), xRadius: 190, yRadius: 190)
        g.saveGState()
        g.setShadow(offset: .init(width: 0, height: -14), blur: 32, color: color(0x142965, 0.35).cgColor)
        color(0x3d48e7).setFill()
        box.fill()
        g.restoreGState()
        NSGradient(colors: [color(0x10ddfd), color(0x166cf2), color(0x5940ef), color(0xb466fd)])!.draw(
            in: box, angle: -55)
        color(0xffffff, 0.34).setStroke()
        box.lineWidth = 6
        box.stroke()
        g.translateBy(x: 512, y: 512)
        g.setLineCap(.round)
        g.setLineJoin(.round)
        g.setShadow(offset: .init(width: 0, height: -9), blur: 18, color: color(0x152075, 0.38).cgColor)
        for _ in 0..<4 {
            g.setStrokeColor(NSColor.white.cgColor)
            g.setLineWidth(57)
            g.move(to: .init(x: -252, y: 121))
            g.addLine(to: .init(x: -252, y: 186))
            g.addQuadCurve(to: .init(x: -186, y: 252), control: .init(x: -252, y: 252))
            g.addLine(to: .init(x: -121, y: 252))
            g.strokePath()
            g.rotate(by: .pi / 2)
        }
        let outer = NSBezierPath(ovalIn: CGRect(x: -151, y: -151, width: 302, height: 302))
        NSGradient(colors: [.white, color(0xc0f8ff)])!.draw(in: outer, angle: -64)
        let inner = NSBezierPath(ovalIn: CGRect(x: -97, y: -97, width: 194, height: 194))
        NSGradient(colors: [color(0x1c226e), color(0x464dfc), color(0x29dbff)])!.draw(in: inner, angle: -65)
        NSColor.white.setFill()
        NSBezierPath(ovalIn: CGRect(x: -57, y: 12, width: 43, height: 43)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try rep.representation(using: .png, properties: [:])!.write(
            to: URL(fileURLWithPath: ".build/PrismShot.iconset/icon_\(side)x\(side)\(suffix).png"))
    }
}
