import SwiftUI

// All measurements are in display points. The image itself keeps its full aspect ratio.
struct PreviewStackLayout {
    static let margin: CGFloat = 18
    static let gap: CGFloat = 10
    static let pagerSize = CGSize(width: 166, height: 32)
    static let maxHeight: CGFloat = 144
    let frames: [Int: CGRect]
    let page: Int
    let pageCount: Int
    let pager: CGRect?
    let left: Bool

    static func size(aspect: CGFloat, maxWidth: CGFloat) -> CGSize {
        let ratio = aspect.isFinite && aspect > 0 ? aspect : 16.0 / 9
        let width = min(maxWidth, max(182, (maxHeight * ratio).rounded()))
        return CGSize(width: width, height: min(maxHeight, max(88, (width / ratio).rounded())))
    }

    init(aspects: [CGFloat], in bounds: CGRect, maxWidth: CGFloat, corner: String, page requested: Int) {
        let area = bounds.insetBy(dx: Self.margin, dy: Self.margin)
        let sizes = aspects.map { Self.size(aspect: $0, maxWidth: min(area.width, maxWidth)) }
        let total = sizes.reduce(-Self.gap) { $0 + $1.height + Self.gap }
        let overflow = total > area.height
        let available = area.height - (overflow ? Self.pagerSize.height + Self.gap : 0)
        var ranges = [Range<Int>]()
        var start = 0
        var used: CGFloat = 0
        for (i, size) in sizes.enumerated() {
            if i > start && used + size.height > available {
                ranges.append(start..<i)
                start = i
                used = 0
            }
            used += size.height + Self.gap
        }
        ranges.append(start..<sizes.count)
        pageCount = ranges.count
        let index = min(max(0, requested), ranges.count - 1)
        page = index
        let fromLeft = corner.hasSuffix("left")
        let fromTop = corner.hasPrefix("Top")
        left = fromLeft
        var offset: CGFloat = 0
        func next(_ size: CGSize) -> CGRect {
            defer { offset += size.height + Self.gap }
            return CGRect(
                x: fromLeft ? area.minX : area.maxX - size.width,
                y: fromTop ? area.maxY - offset - size.height : area.minY + offset,
                width: size.width, height: size.height)
        }
        var positions = [Int: CGRect]()
        for i in ranges[index] { positions[i] = next(sizes[i]) }
        frames = positions
        pager = overflow ? next(Self.pagerSize) : nil
    }
}

private struct PreviewEntry {
    let clip: Clip
    var display: CGDirectDisplayID
    let aspect: CGFloat

    init(_ clip: Clip, on screen: NSScreen) {
        self.clip = clip
        display = screen.displayID
        if !clip.isVideo, let src = CGImageSourceCreateWithURL(clip.url as CFURL, nil),
            let info = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
            let w = info[kCGImagePropertyPixelWidth] as? CGFloat,
            let h = info[kCGImagePropertyPixelHeight] as? CGFloat, h > 0
        {
            aspect = w / h
        } else {
            aspect = 16.0 / 9
        }
    }
}

// These are nonactivating windows. Hovering or copying never moves keyboard focus out of another app.
@MainActor final class PreviewPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    private var inserted = false
    private var left = true

    init() {
        super.init(
            contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        level = .statusBar
    }

    func present(at target: CGRect, fromLeft: Bool) {
        left = fromLeft
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !inserted {
            inserted = true
            alphaValue = 0
            setFrame(reduced ? target : target.offsetBy(dx: left ? -34 : 34, dy: -6), display: true)
        }
        if !isVisible { orderFrontRegardless() }
        guard frame != target || alphaValue < 1 else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduced ? 0 : 0.25
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.18, 0.88, 0.26, 1)
            animator().setFrame(target, display: true)
            animator().alphaValue = 1
        }
    }

    func retire() {
        ignoresMouseEvents = true
        guard isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            orderOut(nil)
            return
        }
        let target = frame.offsetBy(dx: left ? -44 : 44, dy: 0)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().setFrame(target, display: true)
            animator().alphaValue = 0
        } completionHandler: { [self] in
            orderOut(nil)
        }
    }
}

@MainActor final class Overlays {
    var pins = [UUID: KeyPanel]()
    private var entries = [PreviewEntry]()
    private var panels = [UUID: PreviewPanel]()
    private var pagers = [CGDirectDisplayID: PreviewPanel]()
    private var pages = [CGDirectDisplayID: Int]()
    private var hidden = false
    private let focus = PreviewFocus()
    private let closeKey = PreviewCloseKey()
    var handlesCloseShortcut: Bool { closeKey.registered }
    var hasPreviews: Bool { !entries.isEmpty }

    func hideForCapture() {
        hidden = true
        clearHover()
        panels.values.forEach { $0.orderOut(nil) }
        pagers.values.forEach { $0.orderOut(nil) }
    }

    func restoreAfterCapture() {
        hidden = false
        reflow()
    }

    private func clearHover() {
        focus.hovered = nil
        closeKey.unregister()
    }

    func hover(_ id: UUID, _ inside: Bool) {
        if inside, !hidden, let panel = panels[id], panel.isVisible {
            focus.hovered = id
            closeKey.register()
        } else if focus.hovered == id {
            clearHover()
        }
    }

    @discardableResult func dismissHovered(at point: CGPoint = NSEvent.mouseLocation) -> Bool {
        guard let id = focus.hovered, let panel = panels[id], panel.isVisible,
            panel.frame.contains(point), let entry = entries.first(where: { $0.clip.id == id })
        else {
            clearHover()
            return false
        }
        dismiss(entry.clip)
        return true
    }

    func dismiss(_ clip: Clip) {
        entries.removeAll { $0.clip.id == clip.id }
        if focus.hovered == clip.id { clearHover() }
        reflow()
    }

    func dismissAll() {
        entries.removeAll()
        pages.removeAll()
        clearHover()
        reflow()
    }

    func show(_ clip: Clip, screen: NSScreen? = nil) {
        let entry = PreviewEntry(clip, on: screen ?? .pointer)
        entries.removeAll { $0.clip.id == clip.id }
        entries.insert(entry, at: 0)
        pages[entry.display] = 0
        reflow()
    }

    // Only the current page owns windows and decoded thumbnails. Never discard an earlier preview to make room.
    func reflow() {
        guard !hidden, let fallback = NSScreen.main else { return }
        let screens = NSScreen.screens
        let displays = Set(screens.map(\.displayID))
        for i in entries.indices where !displays.contains(entries[i].display) {
            entries[i].display = fallback.displayID
        }
        var visible = Set<UUID>()
        var needsPager = Set<CGDirectDisplayID>()
        for screen in screens {
            let display = screen.displayID
            let stack = entries.filter { $0.display == display }
            guard !stack.isEmpty else { continue }
            let layout = PreviewStackLayout(
                aspects: stack.map(\.aspect), in: screen.visibleFrame,
                maxWidth: Defaults.prefs.double(forKey: "size"), corner: Defaults.string("position"),
                page: pages[display, default: 0])
            pages[display] = layout.page
            for index in layout.frames.keys.sorted(by: >) {
                let clip = stack[index].clip
                let id = clip.id
                visible.insert(id)
                let panel = panels[id] ?? PreviewPanel()
                if panels[id] == nil {
                    panels[id] = panel
                    panel.contentView = NSHostingView(
                        rootView: QuickAccess(clip: clip, focus: focus, hover: { [weak self] in self?.hover(id, $0) })
                    )
                }
                panel.present(at: layout.frames[index]!, fromLeft: layout.left)
            }
            if let frame = layout.pager {
                needsPager.insert(display)
                let panel = pagers[display] ?? PreviewPanel()
                pagers[display] = panel
                let pager = PreviewPager(page: layout.page, count: layout.pageCount) { [weak self] next in
                    self?.pages[display] = next
                    self?.reflow()
                }
                if let view = panel.contentView as? NSHostingView<PreviewPager> {
                    view.rootView = pager
                } else {
                    panel.contentView = NSHostingView(rootView: pager)
                }
                panel.present(at: frame, fromLeft: layout.left)
            }
        }
        for id in Set(panels.keys).subtracting(visible) {
            if focus.hovered == id { clearHover() }
            panels.removeValue(forKey: id)?.retire()
        }
        for display in Set(pagers.keys).subtracting(needsPager) {
            pagers.removeValue(forKey: display)?.retire()
            pages[display] = nil
        }
    }
}

private struct PreviewPager: View {
    let page: Int
    let count: Int
    let change: (Int) -> Void
    var body: some View {
        HStack {
            GlyphButton("chevron.left", "Newer previews", size: 26) { change(page - 1) }.disabled(page == 0)
            Spacer(minLength: 0)
            Image(systemName: "square.stack")
            Text("\(page + 1) / \(count)").monospacedDigit()
            Spacer(minLength: 0)
            GlyphButton("chevron.right", "Older previews", size: 26) { change(page + 1) }.disabled(page + 1 == count)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 6).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThickMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.24)))
        .environment(\.colorScheme, .dark)
    }
}

@MainActor private final class PreviewFocus: ObservableObject {
    @Published var hovered: UUID?
}

private struct QuickAccess: View {
    let clip: Clip
    @ObservedObject var focus: PreviewFocus
    let hover: (Bool) -> Void
    private var inside: Bool { focus.hovered == clip.id }
    @State private var image: CGImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)

    private func close() { App.shared.overlays.dismiss(clip) }

    var body: some View {
        ZStack {
            Color(rgb: 0x252834)
            if let image {
                GeometryReader { proxy in
                    let size = proxy.size
                    let bitmap = Image(decorative: image, scale: 1).resizable()
                    let ratio = CGFloat(image.width) / CGFloat(image.height)
                    if abs(ratio - size.width / max(1, size.height)) > 0.02 {
                        // Fill only the unused space behind a letterboxed image. The foreground stays uncropped.
                        bitmap.scaledToFill().frame(width: size.width, height: size.height)
                            .clipped().blur(radius: 12, opaque: true).opacity(0.46)
                    }
                    bitmap.scaledToFit().frame(width: size.width, height: size.height)
                }
            } else {
                ProgressView().controlSize(.small)
            }
            if clip.moving {
                Image(systemName: "play.fill").font(.system(size: 15))
                    .frame(width: 36, height: 36).background(.black.opacity(0.62), in: Circle())
            }
        }
        .contentShape(shape)
        .onTapGesture { App.shared.open(clip) }
        .onDrag { NSItemProvider(contentsOf: clip.url)! }
        .overlay {
            LinearGradient(
                colors: [.black.opacity(0.32), .clear, .black.opacity(0.42)],
                startPoint: .top, endPoint: .bottom
            ).opacity(inside ? 1 : 0).allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) {
            corner(-1, -1) {
                GlyphButton("xmark", "Dismiss (⌘W)", size: 26, action: close)
            }
        }
        .overlay(alignment: .topTrailing) {
            corner(1, -1) {
                if !clip.moving {
                    GlyphButton("pin", "Pin", size: 26) { App.shared.overlays.pin(clip) }
                }
                Menu {
                    ClipOptions(clip: clip)
                    Divider()
                    Button("Dismiss Preview", action: close)
                    Button("Dismiss All Previews") { App.shared.overlays.dismissAll() }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 14, weight: .bold))
                        .frame(width: 26, height: 26).contentShape(Circle())
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("More").help("More")
            }
        }
        .overlay(alignment: .bottomLeading) {
            corner(-1, 1) {
                GlyphButton(clip.moving ? "play.fill" : "pencil.tip", clip.moving ? "Open" : "Annotate", size: 27) {
                    App.shared.open(clip)
                }
                if !clip.moving {
                    GlyphButton("text.viewfinder", "Copy Text", size: 27) { App.shared.read(clip) }
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            corner(1, 1) {
                GlyphButton("square.and.arrow.down", "Save", size: 27) { App.shared.save(clip) }
                GlyphButton("doc.on.doc", "Copy", size: 27) { App.shared.copy(clip) }
            }
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(.white.opacity(inside ? 0.86 : 0.48), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .environment(\.colorScheme, .dark)
        .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: inside)
        .onHover(perform: hover)
        .onDisappear { hover(false) }
        .contextMenu {
            ClipOptions(clip: clip)
            Divider()
            Button("Dismiss Preview", action: close)
            Button("Dismiss All Previews") { App.shared.overlays.dismissAll() }
        }
        .task(id: clip.id) { image = try? await Media.thumbnail(clip.url) }
    }

    private func corner<Actions: View>(_ x: CGFloat, _ y: CGFloat, @ViewBuilder actions: () -> Actions) -> some View {
        HStack(spacing: 1, content: actions)
            .padding(2)
            .background(.black.opacity(0.72), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.22)).allowsHitTesting(false))
            .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
            .padding(7)
            .scaleEffect(inside || reduceMotion ? 1 : 0.84)
            .offset(x: inside || reduceMotion ? 0 : x * 7, y: inside || reduceMotion ? 0 : y * 7)
            .opacity(inside ? 1 : 0)
            .allowsHitTesting(inside)
            .accessibilityHidden(!inside)
    }
}
