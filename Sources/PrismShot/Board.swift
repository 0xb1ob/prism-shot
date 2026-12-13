import SwiftUI

struct CanvasHost: NSViewRepresentable {
    @ObservedObject var model: EditorModel
    func makeNSView(context: Context) -> DrawingBoard {
        let v = DrawingBoard()
        v.clipsToBounds = true
        v.model = model
        model.board = v
        v.registerForDraggedTypes([.fileURL, .png, .tiff])
        return v
    }
    func updateNSView(_ v: DrawingBoard, context: Context) {
        v.needsDisplay = true
        v.window?.invalidateCursorRects(for: v)
    }
}

@MainActor final class DrawingBoard: NSView {
    var model: EditorModel!
    var down: CGPoint?
    var initial: Mark?
    var draft: Mark?
    var handle: Int?
    var changed = false
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { DispatchQueue.main.async { [weak self] in self?.window?.makeFirstResponder(self) } }
    }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: model.tool == .select ? .arrow : model.tool == .text ? .iBeam : .crosshair)
    }
    var scale: CGFloat {
        let s = model.artwork.layout.size
        return max(0.001, min((bounds.width - 60) / s.width, (bounds.height - 60) / s.height, 1) * model.zoom)
    }
    var outer: CGRect {
        let size = model.artwork.layout.size
        let w = size.width * scale
        let h = size.height * scale
        let x = max(0, (w - bounds.width) / 2 + 36)
        let y = max(0, (h - bounds.height) / 2 + 36)
        return CGRect(
            x: bounds.midX - w / 2 + min(x, max(-x, model.pan.x)),
            y: bounds.midY - h / 2 + min(y, max(-y, model.pan.y)), width: w, height: h)
    }
    var origin: CGPoint {
        let inside = model.artwork.layout.inside
        return outer.origin.moved(inside.minX * scale, inside.minY * scale)
    }
    func position(_ e: NSEvent) -> CGPoint {
        let p = convert(e.locationInWindow, from: nil)
        return CGPoint(x: (p.x - origin.x) / scale, y: (p.y - origin.y) / scale)
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext, let model else { return }
        let target = outer
        g.saveGState()
        defer { g.restoreGState() }
        g.setShadow(
            offset: CGSize(width: 0, height: -4), blur: 14, color: NSColor.black.withAlphaComponent(0.19).cgColor)
        g.setFillColor(NSColor.white.cgColor)
        g.fill(target)
        g.setShadow(offset: .zero, blur: 0, color: nil)
        g.translateBy(x: target.minX, y: target.minY)
        g.scaleBy(x: scale, y: scale)
        var art = model.artwork
        if let draft { art.marks.append(draft) }
        art.draw(in: g)
        g.translateBy(x: art.layout.inside.minX, y: art.layout.inside.minY)
        if let r = model.cropRect {
            g.saveGState()
            g.addRect(art.bounds)
            g.addRect(r)
            g.clip(using: .evenOdd)
            g.setFillColor(NSColor.black.withAlphaComponent(0.62).cgColor)
            g.fill(art.bounds)
            g.restoreGState()
            g.setLineWidth(1.6 / scale)
            g.setStrokeColor(NSColor.white.cgColor)
            g.stroke(r)
        }
        if let selected = model.selected, draft == nil {
            let rect = selected.bounds.expanded(3 / scale)
            g.setLineWidth(1.4 / scale)
            g.setStrokeColor(NSColor.systemBlue.cgColor)
            g.stroke(rect)
            if selected.resizable {
                for p in rect.corners {
                    let handle = CGRect(origin: p, size: .zero).expanded(4 / scale)
                    g.setFillColor(NSColor.white.cgColor)
                    g.fill(handle)
                    g.stroke(handle)
                }
            }
        }
    }
    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        let p = position(e)
        changed = false
        initial = nil
        draft = nil
        handle = nil
        down = nil
        guard model.artwork.bounds.expanded(8 / scale).contains(p) else {
            model.clearSelection()
            return
        }
        down = model.artwork.bounds.clamp(p)
        if let selected = model.selected, selected.resizable,
            let i = selected.bounds.expanded(3 / scale).corners.firstIndex(where: { $0.distance(p) < 8 / scale })
        {
            initial = selected
            handle = i
            return
        }
        if model.tool == .select || model.selected?.hit(p, tolerance: 5 / scale) == true {
            let m = model.artwork.marks.last { $0.hit(p, tolerance: 5 / scale) }
            model.select(m)
            if e.clickCount == 2, let m, m.tool == .text {
                model.text(m.a, edit: m)
                return
            }
            initial = m
            return
        }
        model.clearSelection()
        if model.tool == .text {
            model.text(p)
            return
        }
        if model.tool == .crop { return }
        var m = Mark(tool: model.tool, a: p, b: p, color: model.color, width: model.weight)
        if model.tool == .step {
            m.text = String(
                1 + (model.artwork.marks.filter { $0.tool == .step }.compactMap { Int($0.text) }.max() ?? 0))
            model.checkpoint()
            model.artwork.marks.append(m)
            model.select(m)
            return
        }
        if model.tool == .pen { m.points = [p] }
        draft = m
    }
    override func mouseDragged(with e: NSEvent) {
        guard let start = down else { return }
        var p = model.artwork.bounds.clamp(position(e))
        if let initial, let i = model.selectedIndex {
            if !changed {
                model.checkpoint()
                changed = true
            }
            var mark = initial.moved(p.x - start.x, p.y - start.y)
            if let h = handle {
                mark = initial
                let corner = initial.bounds.corners[h]
                if abs(corner.x - initial.a.x) < 0.1 { mark.a.x = p.x } else { mark.b.x = p.x }
                if abs(corner.y - initial.a.y) < 0.1 { mark.a.y = p.y } else { mark.b.y = p.y }
            }
            model.artwork.marks[i] = mark
        } else {
            if e.modifierFlags.contains(.shift) {
                if [.arrow, .line].contains(model.tool) {
                    let a = (atan2(p.y - start.y, p.x - start.x) / (.pi / 4)).rounded() * .pi / 4
                    p = start.moved(cos(a) * p.distance(start), sin(a) * p.distance(start))
                } else {
                    let side = min(abs(p.x - start.x), abs(p.y - start.y))
                    p = start.moved((p.x < start.x ? -1 : 1) * side, (p.y < start.y ? -1 : 1) * side)
                }
            }
            if model.tool == .crop { model.cropRect = CGRect(start, p) }
            draft?.b = p
            if draft?.tool == .pen { draft?.points.append(p) }
        }
        needsDisplay = true
    }
    override func mouseUp(with e: NSEvent) {
        defer {
            draft = nil
            initial = nil
            down = nil
            needsDisplay = true
        }
        guard let draft, draft.a.distance(draft.b) * scale >= 1 || draft.points.count > 1 else { return }
        model.checkpoint()
        model.artwork.marks.append(draft)
        model.select(draft)
    }
    override func scrollWheel(with e: NSEvent) {
        if e.modifierFlags.contains(.command) {
            model.zoom = min(20, max(0.2, model.zoom * (1 + e.scrollingDeltaY * 0.01)))
        } else {
            let x = max(0, (outer.width - bounds.width) / 2 + 36)
            let y = max(0, (outer.height - bounds.height) / 2 + 36)
            let p = model.pan.moved(e.scrollingDeltaX, e.scrollingDeltaY)
            model.pan = CGPoint(x: min(x, max(-x, p.x)), y: min(y, max(-y, p.y)))
        }
    }
    override func magnify(with e: NSEvent) { model.zoom = max(0.2, min(20, model.zoom * (1 + e.magnification))) }
    @objc func undo(_ sender: Any?) { model.undo() }
    @objc func redo(_ sender: Any?) { model.redo() }
    @objc func copy(_ sender: Any?) { model.copy() }
    @objc func paste(_ sender: Any?) { if let image = NSImage(pasteboard: .general)?.pixels { model.insert(image) } }
    override func keyDown(with e: NSEvent) {
        let key = e.charactersIgnoringModifiers?.lowercased() ?? ""
        if e.modifierFlags.contains(.command) {
            switch key {
            case "s": model.save(ask: e.modifierFlags.contains(.shift))
            case "d": model.duplicate()
            case "0": model.fit()
            case "+", "=": model.zoom = min(20, model.zoom * 1.25)
            case "-": model.zoom = max(0.2, model.zoom / 1.25)
            default: super.keyDown(with: e)
            }
        } else if e.keyCode == 53 {
            model.choose(.select)
        } else if e.keyCode == 51 || e.keyCode == 117 {
            model.delete()
        } else if e.keyCode == 36 {
            model.crop()
        } else if (123...126).contains(e.keyCode), let i = model.selectedIndex {
            let d: CGFloat = e.modifierFlags.contains(.shift) ? 10 : 1
            model.checkpoint()
            model.artwork.marks[i] = model.artwork.marks[i].moved(
                e.keyCode == 123 ? -d : e.keyCode == 124 ? d : 0, e.keyCode == 125 ? d : e.keyCode == 126 ? -d : 0)
        } else if let tool = Tool.allCases.first(where: { $0.key == key }) {
            model.choose(tool)
        }
    }
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let board = sender.draggingPasteboard
        if let url = (board.readObjects(forClasses: [NSURL.self]) as? [URL])?.first, let image = Media.decode(url) {
            model.insert(image)
            return true
        }
        if let image = NSImage(pasteboard: board)?.pixels {
            model.insert(image)
            return true
        }
        return false
    }
}
