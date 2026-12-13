import SwiftUI
import UniformTypeIdentifiers

@MainActor final class EditorModel: ObservableObject {
    @Published var artwork: Artwork
    @Published var tool = Tool.arrow
    @Published var selection: UUID?
    @Published var color = 0xff3b48
    @Published var weight: CGFloat
    @Published var caption = false
    @Published var zoom: CGFloat = 1
    @Published var pan = CGPoint.zero
    @Published var framing = false
    @Published var cropRect: CGRect?
    @Published var busy = false
    @Published var output = Defaults.string("format")
    weak var window: NSWindow?
    weak var board: DrawingBoard?
    let title: String
    private var past = [Artwork]()
    private var future = [Artwork]()
    private var revision = 0
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }
    var selectedIndex: Int? { artwork.marks.firstIndex { $0.id == selection } }
    var selected: Mark? { selectedIndex.map { artwork.marks[$0] } }
    init(_ artwork: Artwork, title: String) {
        self.artwork = artwork
        self.title = title
        weight = max(3, min(14, round(max(artwork.base.size.width, artwork.base.size.height) / 240)))
    }
    func checkpoint() {
        past.append(artwork)
        if past.count > 70 { past.removeFirst() }
        future.removeAll()
        revision += 1
        window?.isDocumentEdited = true
    }
    func undo() {
        guard let last = past.popLast() else { return }
        future.append(artwork)
        artwork = last
        clearSelection()
        revision += 1
        window?.isDocumentEdited = true
    }
    func redo() {
        guard let next = future.popLast() else { return }
        past.append(artwork)
        artwork = next
        clearSelection()
        revision += 1
        window?.isDocumentEdited = true
    }
    func clearSelection() {
        selection = nil
        cropRect = nil
    }
    func focus() { if let board { window?.makeFirstResponder(board) } }
    func choose(_ value: Tool) {
        if value == .image {
            let p = NSOpenPanel()
            p.allowedContentTypes = [.image]
            if p.runModal() == .OK, let url = p.url, let image = Media.decode(url) { insert(image) }
            return
        }
        clearSelection()
        framing = false
        tool = value
        if value == .highlighter { color = 0xffda25 }
        focus()
    }
    func select(_ m: Mark?) {
        selection = m?.id
        if let m {
            weight = m.width
            color = m.color
            caption = m.caption
        }
    }
    func restyle() {
        if let i = selectedIndex {
            checkpoint()
            var m = artwork.marks[i]
            m.color = color
            m.width = weight
            m.caption = caption
            artwork.marks[i] = m
        }
        focus()
    }
    func delete() {
        guard let i = selectedIndex else { return }
        checkpoint()
        artwork.marks.remove(at: i)
        clearSelection()
    }
    func duplicate() {
        guard var copy = selected?.moved(18, 18) else { return }
        checkpoint()
        copy.id = UUID()
        artwork.marks.append(copy)
        select(copy)
        tool = .select
    }
    func insert(_ image: CGImage) {
        guard let data = try? Media.encode(image) else { return }
        let box = artwork.bounds
        let scale = min(1, box.width * 0.6 / image.size.width, box.height * 0.6 / image.size.height)
        let dx = image.size.width * scale / 2
        let dy = image.size.height * scale / 2
        let mark = Mark(
            tool: .image, a: box.middle.moved(-dx, -dy), b: box.middle.moved(dx, dy), color: color, width: weight,
            photo: data)
        checkpoint()
        artwork.marks.append(mark)
        choose(.select)
        select(mark)
    }
    func text(_ at: CGPoint, edit: Mark? = nil) {
        let a = NSAlert()
        a.messageText = "Text"
        a.addButton(withTitle: edit == nil ? "Add Text" : "Apply")
        a.addButton(withTitle: "Cancel")
        let field = NSTextField(string: edit?.text ?? "")
        field.placeholderString = "Type a label"
        field.frame = CGRect(x: 0, y: 0, width: 320, height: 27)
        a.accessoryView = field
        a.window.initialFirstResponder = field
        guard a.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else { return }
        checkpoint()
        var mark = edit ?? Mark(tool: .text, a: at, b: at, color: color, width: weight, caption: caption)
        mark.text = field.stringValue
        if let i = artwork.marks.firstIndex(where: { $0.id == mark.id }) {
            artwork.marks[i] = mark
        } else {
            artwork.marks.append(mark)
        }
        select(mark)
        focus()
    }
    func crop() {
        guard let r = cropRect?.integral.intersection(artwork.bounds), r.width >= 2, r.height >= 2,
            let image = artwork.base.cropping(to: r)
        else { return }
        checkpoint()
        let marks = artwork.marks.filter { $0.bounds.expanded($0.width).intersects(r) }.map {
            $0.moved(-r.minX, -r.minY)
        }
        artwork = Artwork(base: image, marks: marks, frame: artwork.frame)
        choose(.select)
        fit()
    }
    func fit() {
        pan = .zero
        zoom = 1
    }
    func transform(_ mode: String) {
        var size = artwork.base.size
        if mode == "resize" {
            let a = NSAlert()
            a.messageText = "Resize image"
            a.informativeText =
                "Width in pixels. Height scales proportionally. This flattens annotations and can be undone."
            let field = NSTextField(string: "\(artwork.base.width)")
            field.frame = CGRect(x: 0, y: 0, width: 220, height: 25)
            a.accessoryView = field
            a.window.initialFirstResponder = field
            a.addButton(withTitle: "Resize")
            a.addButton(withTitle: "Cancel")
            guard a.runModal() == .alertFirstButtonReturn else { return }
            let width = field.integerValue
            guard (1...60000).contains(width) else {
                App.shared.toast("Choose a width from 1 to 60,000 px")
                return
            }
            size = CGSize(width: CGFloat(width), height: max(1, round(size.height / size.width * CGFloat(width))))
        } else if mode == "rotate" {
            size = CGSize(width: size.height, height: size.width)
        }
        guard let base = artwork.rendered(framed: false),
            let result = Artwork.bitmap(
                size,
                draw: { g in
                    var target = size
                    if mode == "rotate" {
                        g.translateBy(x: size.width, y: 0)
                        g.rotate(by: .pi / 2)
                        target = base.size
                    } else if mode == "flip" {
                        g.translateBy(x: size.width, y: 0)
                        g.scaleBy(x: -1, y: 1)
                    }
                    g.paint(base, CGRect(origin: .zero, size: target))
                })
        else {
            App.shared.toast("Image is too large")
            return
        }
        checkpoint()
        artwork = Artwork(base: result, frame: artwork.frame)
        clearSelection()
        fit()
    }
    func frameBinding<T>(_ key: WritableKeyPath<FrameStyle, T>) -> Binding<T> {
        Binding(
            get: { self.artwork.frame[keyPath: key] },
            set: { v in
                self.checkpoint()
                self.artwork.frame[keyPath: key] = v
                self.focus()
            })
    }
    func render() -> CGImage? {
        guard let result = artwork.rendered() else {
            App.shared.toast("Image is too large. Reduce padding or resize.")
            return nil
        }
        return result
    }
    func copy() {
        guard let image = render() else { return }
        App.shared.copy(image)
    }
    func save(ask: Bool = false, project: Bool = false) {
        guard !busy else { return }
        let snapshot = artwork
        let version = revision
        let name =
            (title as NSString).deletingPathExtension.isEmpty || title.contains(" at ")
            ? title : (title as NSString).deletingPathExtension
        do {
            guard let url = try App.shared.exportURL(name, ext: project ? "prismshot" : output, ask: ask || project)
            else { return }
            busy = true
            Task {
                defer { busy = false }
                do {
                    if project {
                        try await Task.detached { try snapshot.project().write(to: url, options: .atomic) }.value
                    } else {
                        guard let image = snapshot.rendered() else { throw Failure("The result is too large.") }
                        try await Media.write(image, to: url)
                    }
                    if version == revision { window?.isDocumentEdited = false }
                    App.shared.toast("Saved  \(url.lastPathComponent)")
                } catch { App.shared.alert(error) }
            }
        } catch { App.shared.alert(error) }
    }
}
