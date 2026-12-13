import AppKit
import CoreImage

extension NSColor {
    convenience init(rgb: Int) {
        self.init(
            srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
    var rgb: Int {
        let c = usingColorSpace(.sRGB) ?? .black
        func byte(_ v: CGFloat) -> Int { Int((max(0, min(v, 1)) * 255).rounded()) }
        return (byte(c.redComponent) << 16) | (byte(c.greenComponent) << 8) | byte(c.blueComponent)
    }
}
extension CGRect {
    init(_ a: CGPoint, _ b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }
    var middle: CGPoint { CGPoint(x: midX, y: midY) }
    var end: CGPoint { CGPoint(x: maxX, y: maxY) }
    var corners: [CGPoint] { [origin, CGPoint(x: maxX, y: minY), end, CGPoint(x: minX, y: maxY)] }
    func expanded(_ amount: CGFloat) -> CGRect { insetBy(dx: -amount, dy: -amount) }
    func clamp(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(maxX, max(minX, p.x)), y: min(maxY, max(minY, p.y)))
    }
}
extension CGPoint {
    func moved(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint { CGPoint(x: x + dx, y: y + dy) }
    func distance(_ p: CGPoint) -> CGFloat { hypot(x - p.x, y - p.y) }
}
extension CGContext {
    func paint(_ image: CGImage, _ rect: CGRect) {
        saveGState()
        translateBy(x: rect.minX, y: rect.maxY)
        scaleBy(x: 1, y: -1)
        draw(image, in: CGRect(origin: .zero, size: rect.size))
        restoreGState()
    }
}

enum Tool: String, CaseIterable, Codable, Identifiable {
    case select, arrow, line, box, fill, oval, pen, highlighter, text, step, blur, pixelate, cover, spotlight, crop,
        image
    var id: Self { self }
    var label: String {
        switch self {
        case .box: return "Rectangle"
        case .fill: return "Filled rectangle"
        case .cover: return "Redact"
        case .step: return "Counter"
        default: return rawValue.capitalized
        }
    }
    var icon: String {
        switch self {
        case .select: "cursorarrow"
        case .arrow: "arrow.up.right"
        case .line: "line.diagonal"
        case .box: "rectangle"
        case .fill: "rectangle.fill"
        case .oval: "oval"
        case .pen: "pencil.tip"
        case .highlighter: "highlighter"
        case .text: "textformat"
        case .step: "1.circle"
        case .blur: "drop.halffull"
        case .pixelate: "checkerboard.rectangle"
        case .spotlight: "lightbulb"
        case .cover: "eye.slash"
        case .crop: "crop"
        case .image: "photo.badge.plus"
        }
    }
    var key: String {
        switch self {
        case .select: "v"
        case .arrow: "a"
        case .line: "l"
        case .box: "r"
        case .fill: "f"
        case .oval: "o"
        case .pen: "p"
        case .highlighter: "h"
        case .text: "t"
        case .step: "n"
        case .blur: "b"
        case .pixelate: "x"
        case .cover: "d"
        case .spotlight: "s"
        case .crop: "c"
        case .image: "i"
        }
    }
}

struct Mark: Codable, Identifiable {
    var id = UUID()
    var tool: Tool
    var a: CGPoint
    var b: CGPoint
    var color: Int
    var width: CGFloat
    var points: [CGPoint] = []
    var text = ""
    var photo: Data?
    var caption = false
    var font: NSFont { .systemFont(ofSize: width * (tool == .step ? 3.4 : 5), weight: .bold) }
    var label: NSAttributedString {
        let inverse = NSColor(rgb: color).usingColorSpace(.deviceGray)?.whiteComponent ?? 0
        let fg: NSColor = caption || tool == .step ? (inverse > 0.75 ? .black : .white) : NSColor(rgb: color)
        return NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: fg])
    }
    var bounds: CGRect {
        switch tool {
        case .text: return CGRect(origin: a, size: label.size()).expanded(width)
        case .step: return CGRect(origin: a, size: .zero).expanded(width * 3.3)
        case .pen: return points.reduce(CGRect(origin: a, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
        default: return CGRect(a, b)
        }
    }
    var resizable: Bool { ![.pen, .step, .text].contains(tool) }
    func moved(_ dx: CGFloat, _ dy: CGFloat) -> Mark {
        var copy = self
        copy.a = a.moved(dx, dy)
        copy.b = b.moved(dx, dy)
        copy.points = points.map { $0.moved(dx, dy) }
        return copy
    }
    func hit(_ p: CGPoint, tolerance: CGFloat) -> Bool {
        guard bounds.expanded(tolerance + width).contains(p) else { return false }
        if tool == .line || tool == .arrow || tool == .pen {
            let path = tool == .pen ? points : [a, b]
            return zip(path, path.dropFirst()).contains { u, v in
                let dx = v.x - u.x
                let dy = v.y - u.y
                let t = min(1, max(0, ((p.x - u.x) * dx + (p.y - u.y) * dy) / max(1, dx * dx + dy * dy)))
                return p.distance(u.moved(t * dx, t * dy)) <= tolerance + width
            }
        }
        return true
    }
}

struct FrameStyle: Codable, Equatable {
    static let palette = [
        [0x3469ff, 0xb062ff, 0xff96bb], [0x0e205e, 0x1871db, 0x42e2ed], [0x106b73, 0x38d0aa, 0xe4fb96],
        [0xfe536e, 0xff9872, 0xffde7a], [0x7135cb, 0xe66dbc, 0xffb284], [0x121326, 0x424d65],
        [0xe3e9fa, 0xfdfdff], [0x060709, 0x060709], [0xffffff, 0xffffff],
    ]
    var style = -1
    var padding: CGFloat = 9
    var radius: CGFloat = 2
    var shadow = true
    var aspect: Double = 0
    var customColor = 0x4c74ff
    var colors: [Int] { Self.palette.indices.contains(style) ? Self.palette[style] : [customColor, customColor] }
    func layout(_ size: CGSize) -> (size: CGSize, inside: CGRect, radius: CGFloat, pad: CGFloat) {
        guard style >= 0 else { return (size, CGRect(origin: .zero, size: size), 0, 0) }
        let unit = min(size.width, size.height) / 100
        let pad = round(padding * unit)
        var w = size.width + 2 * pad
        var h = size.height + 2 * pad
        if aspect > 0 {
            w = max(w, round(aspect * h))
            h = max(h, round(w / aspect))
        }
        let inside = CGRect(
            x: floor((w - size.width) / 2), y: floor((h - size.height) / 2), width: size.width, height: size.height)
        return (CGSize(width: w, height: h), inside, radius * unit, pad)
    }
}

struct Artwork {
    var base: CGImage
    var marks: [Mark] = []
    var frame = FrameStyle()
    var layout: (size: CGSize, inside: CGRect, radius: CGFloat, pad: CGFloat) { frame.layout(base.size) }
    var bounds: CGRect { CGRect(origin: .zero, size: base.size) }
    private static let ci = CIContext(options: [.cacheIntermediates: false])
    static func bitmap(_ size: CGSize, draw: (CGContext) -> Void) -> CGImage? {
        guard size.width > 0, size.height > 0, size.width * size.height <= 120_000_000,
            let ctx = CGContext(
                data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high
        draw(ctx)
        return ctx.makeImage()
    }
    func rendered(framed: Bool = true) -> CGImage? {
        if marks.isEmpty && (!framed || frame.style < 0) { return base }
        return Self.bitmap(framed ? layout.size : base.size) { draw(in: $0, framed: framed) }
    }
    func draw(in g: CGContext, framed: Bool = true) {
        g.saveGState()
        defer { g.restoreGState() }
        if framed && frame.style >= 0 {
            let l = layout
            // In the editor, this context includes the surrounding canvas and inspector.
            g.clip(to: CGRect(origin: .zero, size: l.size))
            let colors = frame.colors.map { NSColor(rgb: $0).cgColor } as CFArray
            if let gradient = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: nil)
            {
                g.drawLinearGradient(
                    gradient, start: .zero, end: CGPoint(x: l.size.width, y: l.size.height), options: [])
            }
            let shape = CGPath(roundedRect: l.inside, cornerWidth: l.radius, cornerHeight: l.radius, transform: nil)
            if frame.shadow {
                g.saveGState()
                g.setShadow(
                    offset: CGSize(width: 0, height: -l.pad * 0.17), blur: l.pad * 0.54,
                    color: NSColor.black.withAlphaComponent(0.38).cgColor)
                g.addPath(shape)
                g.setFillColor(NSColor.black.withAlphaComponent(0.68).cgColor)
                g.fillPath()
                g.restoreGState()
            }
            g.addPath(shape)
            g.clip()
            g.translateBy(x: l.inside.minX, y: l.inside.minY)
        }
        g.clip(to: bounds)
        g.paint(base, bounds)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
        defer { NSGraphicsContext.restoreGraphicsState() }
        for m in marks where m.tool != .spotlight && m.tool != .cover { draw(m, in: g) }
        // Redactions must remain opaque even if a later blur resamples the original.
        for m in marks where m.tool == .cover { draw(m, in: g) }
        let spots = marks.filter { $0.tool == .spotlight }
        if !spots.isEmpty {
            g.saveGState()
            for spot in spots {
                g.addRect(bounds)
                g.addPath(
                    CGPath(
                        roundedRect: spot.bounds, cornerWidth: spot.width, cornerHeight: spot.width, transform: nil))
                g.clip(using: .evenOdd)
            }
            g.setFillColor(NSColor.black.withAlphaComponent(0.6).cgColor)
            g.fill(bounds)
            g.restoreGState()
        }
    }
    private func draw(_ m: Mark, in g: CGContext) {
        let r = m.bounds
        let w = m.width
        let col = NSColor(rgb: m.color)
        g.saveGState()
        defer { g.restoreGState() }
        g.setStrokeColor(col.cgColor)
        g.setFillColor(col.cgColor)
        g.setLineWidth(w)
        g.setLineCap(.round)
        g.setLineJoin(.round)
        switch m.tool {
        case .box:
            g.addPath(CGPath(roundedRect: r, cornerWidth: w * 0.7, cornerHeight: w * 0.7, transform: nil))
            g.strokePath()
        case .oval: g.strokeEllipse(in: r)
        case .fill: g.fill(r)
        case .highlighter:
            g.setAlpha(0.38)
            g.fill(r)
        case .line:
            g.move(to: m.a)
            g.addLine(to: m.b)
            g.strokePath()
        case .arrow:
            let angle = atan2(m.b.y - m.a.y, m.b.x - m.a.x)
            let len = m.a.distance(m.b)
            let head = min(w * 4.4, len * 0.52)
            g.translateBy(x: m.b.x, y: m.b.y)
            g.rotate(by: angle)
            g.move(to: CGPoint(x: -len, y: 0))
            g.addLine(to: CGPoint(x: -head * 0.64, y: 0))
            g.strokePath()
            g.addLines(between: [
                .zero, CGPoint(x: -head, y: head * 0.46), CGPoint(x: -head * 0.72, y: 0),
                CGPoint(x: -head, y: -head * 0.46),
            ])
            g.closePath()
            g.fillPath()
        case .pen:
            g.move(to: m.a)
            for (p, q) in zip(m.points, m.points.dropFirst()) {
                g.addQuadCurve(to: CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2), control: p)
            }
            g.addLine(to: m.b)
            g.strokePath()
        case .text:
            if m.caption {
                g.addPath(CGPath(roundedRect: r, cornerWidth: w, cornerHeight: w, transform: nil))
                g.fillPath()
            }
            m.label.draw(at: m.a)
        case .step:
            g.setStrokeColor(NSColor.white.cgColor)
            g.setLineWidth(w * 0.37)
            g.fillEllipse(in: r)
            g.strokeEllipse(in: r)
            let size = m.label.size()
            m.label.draw(at: m.a.moved(-size.width / 2, -size.height / 2))
        case .cover:
            g.setFillColor(NSColor.black.cgColor)
            g.fill(r.integral)
        case .blur, .pixelate:
            let region = r.integral.intersection(bounds)
            guard !region.isEmpty, let part = base.cropping(to: region) else { return }
            let source = CIImage(cgImage: part)
            let pixel = m.tool == .pixelate
            let filtered = source.clampedToExtent().applyingFilter(
                pixel ? "CIPixellate" : "CIGaussianBlur",
                parameters: [pixel ? kCIInputScaleKey : kCIInputRadiusKey: w * 2.5])
            if let result = Self.ci.createCGImage(filtered, from: source.extent) { g.paint(result, region) }
        case .image:
            if let data = m.photo, let source = CGImageSourceCreateWithData(data as CFData, nil),
                let image = Media.decode(source)
            {
                g.paint(image, r)
            }
        default: break
        }
    }
    func project() throws -> Data {
        let file = Project(image: try Media.encode(base), marks: marks, frame: frame)
        return try PropertyListEncoder().encode(file)
    }
    static func openProject(_ data: Data) throws -> Artwork {
        let file = try PropertyListDecoder().decode(Project.self, from: data)
        guard let reader = CGImageSourceCreateWithData(file.image as CFData, nil),
            let image = Media.decode(reader), (0...50).contains(file.frame.padding),
            (0...50).contains(file.frame.radius), (0...10).contains(file.frame.aspect),
            file.frame.aspect == 0 || file.frame.aspect >= 0.1,
            file.marks.allSatisfy({
                (0.1...200).contains($0.width) && $0.text.count < 100_000
                    && ([$0.a, $0.b] + $0.points).allSatisfy { abs($0.x) < 1e7 && abs($0.y) < 1e7 }
            })
        else {
            throw Failure("This project is invalid or too large.")
        }
        return Artwork(base: image, marks: file.marks, frame: file.frame)
    }
    private struct Project: Codable {
        let image: Data
        let marks: [Mark]
        let frame: FrameStyle
    }
}
