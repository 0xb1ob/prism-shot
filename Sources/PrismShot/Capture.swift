import AppKit
import ScreenCaptureKit

enum Action: String, CaseIterable, Identifiable {
    case panel, area, window, screen, last, scroll, text, record, history, restore, clipboard
    var id: String { rawValue }
    var name: String {
        switch self {
        case .panel: "All-in-One"
        case .area: "Capture Area"
        case .window: "Capture Window"
        case .screen: "Capture Full Screen"
        case .last: "Capture Last Area"
        case .scroll: "Scrolling Capture"
        case .text: "Capture Text / QR"
        case .record: "Record Screen"
        case .history: "Capture History"
        case .restore: "Restore Last Overlay"
        case .clipboard: "Annotate Clipboard"
        }
    }
    var short: String {
        switch self {
        case .area: "Area"
        case .window: "Window"
        case .screen: "Screen"
        case .scroll: "Scroll"
        case .text: "Text"
        case .record: "Record"
        default: name
        }
    }
    var icon: String {
        switch self {
        case .panel: "viewfinder"
        case .area: "rectangle.dashed"
        case .window: "macwindow"
        case .screen: "display"
        case .last: "arrow.counterclockwise"
        case .scroll: "arrow.up.and.down.text.horizontal"
        case .text: "text.viewfinder"
        case .record: "record.circle"
        case .history: "clock.arrow.circlepath"
        case .restore: "rectangle.on.rectangle"
        case .clipboard: "doc.on.clipboard"
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID { (deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0 }
    static var pointer: NSScreen { screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? main ?? screens[0] }
}

struct Source {
    var filter: SCContentFilter
    var screen: NSScreen
    var rect: CGRect?  // Top-left, in display points
    var window = false
    var scale: CGFloat { max(1, CGFloat(filter.pointPixelScale)) }
    var logical: CGSize { rect?.size ?? filter.contentRect.size }
    func config(video: Bool = false) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        config.ignoreShadowsSingleWindow = true
        config.shouldBeOpaque = !window
        config.includeChildWindows = true
        config.showsCursor = Defaults.on(video ? "videoCursor" : "cursor")
        if let rect { config.sourceRect = rect }
        var factor = scale
        if video {
            factor = min(factor, 4096 / logical.width, 2304 / logical.height)
            if Defaults.string("resolution") == "Standard" { factor = min(factor, 1) }
        }
        let width = Int((logical.width * factor).rounded())
        let height = Int((logical.height * factor).rounded())
        config.width = video ? max(2, width / 2 * 2) : width
        config.height = video ? max(2, height / 2 * 2) : height
        return config
    }
    func still() async throws -> CGImage {
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config())
        if window && Defaults.on("shadow") {
            let pad = ceil(36 * scale)
            return Artwork.bitmap(CGSize(width: image.size.width + 2 * pad, height: image.size.height + 2 * pad)) {
                g in
                g.setShadow(
                    offset: CGSize(width: 0, height: -pad / 5), blur: pad * 0.78,
                    color: NSColor.black.withAlphaComponent(0.46).cgColor)
                g.paint(image, CGRect(origin: CGPoint(x: pad, y: pad), size: image.size))
            } ?? image
        }
        return image
    }
    @MainActor static func screens() async throws -> ([Source], [SCWindow]) {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let pid = ProcessInfo.processInfo.processIdentifier
        let hideIcons = Defaults.on("hideIcons")
        // Filter the process so controls that open after the selection are also excluded.
        let excluded = content.applications.filter {
            $0.processID == pid || (hideIcons && $0.bundleIdentifier == "com.apple.finder")
        }
        let keep =
            hideIcons
            ? content.windows.filter {
                $0.owningApplication?.bundleIdentifier == "com.apple.finder"
                    && $0.windowLayer != Int(CGWindowLevelForKey(.desktopIconWindow))
            } : []
        let sources = NSScreen.screens.compactMap { s -> Source? in
            guard let display = content.displays.first(where: { $0.displayID == s.displayID }) else { return nil }
            let filter = SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: keep)
            filter.includeMenuBar = true
            return Source(filter: filter, screen: s)
        }
        let windows = content.windows.filter {
            $0.isOnScreen && $0.windowLayer == 0 && $0.frame.width > 20 && $0.frame.height > 20
                && $0.owningApplication?.processID != pid
        }
        return (sources, windows)
    }
}

@MainActor enum ScreenAccess {
    static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    // Ask for app access once. A system sharing picker would require the user
    // to choose a display again for every screenshot.
    static func prepare() -> Bool {
        if allowed { return true }
        if !requestedThisLaunch {
            requestedThisLaunch = true
            if CGRequestScreenCaptureAccess() || allowed { return true }
        }
        openSettings()
        return false
    }

    private static var requestedThisLaunch = false

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}

@MainActor final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    var onEscape: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onEscape?() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onEscape?() } else { super.keyDown(with: event) }
    }
    init(_ frame: CGRect, passive: Bool = false) {
        super.init(
            contentRect: frame, styleMask: passive ? [.borderless, .nonactivatingPanel] : [.borderless],
            backing: .buffered, defer: false)
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isMovableByWindowBackground = true
    }
}

@MainActor final class AreaSelector {
    var panels = [KeyPanel]()
    private var isCancelled = false
    var continuation: CheckedContinuation<(Source, CGImage?), Error>?
    func choose(_ sources: [Source], windows: [SCWindow], action: Action, window: Bool) async throws -> (
        Source, CGImage?
    ) {
        isCancelled = false
        guard !sources.isEmpty else { throw Failure("No connected display was found.") }
        var views = [SelectionView]()
        for source in sources {
            let frozen = action == .record ? nil : try await source.still()
            guard !isCancelled else { throw CancellationError() }
            let view = SelectionView(frame: CGRect(origin: .zero, size: source.screen.frame.size))
            view.source = source
            view.frozen = frozen
            view.windows = windows
            view.windowMode = window
            view.action = action
            view.finish = { [weak self] result in self?.complete(result) }
            views.append(view)
        }
        NSApp.activate(ignoringOtherApps: true)
        return try await withCheckedThrowingContinuation { pending in
            continuation = pending
            for view in views {
                let panel = KeyPanel(view.source.screen.frame)
                panel.isMovableByWindowBackground = false
                panel.hasShadow = false
                panel.level = .screenSaver
                panel.acceptsMouseMovedEvents = true
                panel.contentView = view
                panel.onEscape = { [weak self] in self?.complete(nil) }
                panel.orderFrontRegardless()
                panel.makeFirstResponder(view)
                panels.append(panel)
            }
            (panels.first { $0.frame.contains(NSEvent.mouseLocation) } ?? panels.first)?.makeKey()
        }
    }
    func complete(_ result: (Source, CGImage?)?) {
        isCancelled = true
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        if let result {
            continuation?.resume(returning: result)
        } else {
            continuation?.resume(throwing: CancellationError())
        }
        continuation = nil
        NSCursor.arrow.set()
    }
}

@MainActor final class SelectionView: NSView {
    var source: Source!
    var windows = [SCWindow]()
    var frozen: CGImage!
    // Holding down the shortcut must not turn an area into a square.
    private var shortcutShiftHeld = NSEvent.modifierFlags.contains(.shift)
    override func flagsChanged(with event: NSEvent) {
        if !event.modifierFlags.contains(.shift) { shortcutShiftHeld = false }
    }
    var windowMode = false
    var action = Action.area
    var finish: (((Source, CGImage?)?) -> Void)?
    var adjusted: CGRect?
    var dragOrigin: CGRect?
    var draggingCorner: Int?
    var bar: PrecisionBar?
    var start: CGPoint?
    var pointer: CGPoint { convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil) }
    var point: CGPoint?
    var target: SCWindow? {
        let origin = CGDisplayBounds(source.screen.displayID).origin
        let p = point ?? pointer
        return windows.first { $0.frame.contains(p.moved(origin.x, origin.y)) }
    }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self,
                userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) {
        window?.makeKey()
        mouseMoved(with: event)
    }
    override func mouseExited(with event: NSEvent) {
        point = nil
        needsDisplay = true
    }
    override func mouseMoved(with event: NSEvent) {
        point = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }
    override func mouseDown(with event: NSEvent) {
        mouseMoved(with: event)
        if !event.modifierFlags.contains(.shift) { shortcutShiftHeld = false }
        guard !windowMode, let point else { return }
        window?.makeFirstResponder(self)
        if let adjusted {
            draggingCorner = adjusted.corners.firstIndex { $0.distance(point) < 12 }
            if adjusted.contains(point) || draggingCorner != nil {
                dragOrigin = adjusted
            } else {
                self.adjusted = nil
                bar?.removeFromSuperview()
                bar = nil
            }
        }
        start = point
    }
    override func rightMouseDown(with event: NSEvent) { finish?(nil) }
    override func mouseDragged(with event: NSEvent) {
        var p = bounds.clamp(convert(event.locationInWindow, from: nil))
        if let initial = dragOrigin, let start {
            if let i = draggingCorner {
                let a = initial.corners[(i + 2) % 4]
                if let ratio = bar?.ratio {
                    let w = min(abs(p.x - a.x), abs(p.y - a.y) * ratio)
                    p = a.moved(p.x < a.x ? -w : w, p.y < a.y ? -w / ratio : w / ratio)
                }
                adjust(to: CGRect(a, p).integral)
            } else {
                adjust(to: initial.offsetBy(dx: round(p.x - start.x), dy: round(p.y - start.y)))
            }
            return
        }
        if let start, !shortcutShiftHeld, event.modifierFlags.contains(.shift) {
            let side = min(abs(p.x - start.x), abs(p.y - start.y))
            p = start.moved((p.x < start.x ? -1 : 1) * side, (p.y < start.y ? -1 : 1) * side)
        }
        point = p
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        if dragOrigin != nil {
            dragOrigin = nil
            draggingCorner = nil
            start = nil
            if event.clickCount == 2 { acceptAdjusted() }
            return
        }
        if windowMode {
            guard let w = target else {
                NSSound.beep()
                return
            }
            finish?(
                (
                    Source(filter: SCContentFilter(desktopIndependentWindow: w), screen: source.screen, window: true),
                    nil
                ))
        } else if let start, let point {
            let rect = CGRect(start, point).integral.intersection(bounds)
            self.start = nil
            guard rect.width >= 2, rect.height >= 2 else {
                needsDisplay = true
                return
            }
            if event.modifierFlags.contains(.option) || Defaults.on("adjustFirst") {
                adjust(to: rect)
            } else {
                submit(rect)
            }
        }
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: finish?(nil)
        case 49 where !windows.isEmpty && [.area, .window, .record].contains(action):
            adjusted = nil
            bar?.removeFromSuperview()
            bar = nil
            start = nil
            windowMode.toggle()
            needsDisplay = true
        case 36 where !windowMode:
            if adjusted != nil { acceptAdjusted() } else { finish?((source, frozen)) }
        case 123...126:
            if let adjusted {
                let d: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1 / source.scale
                adjust(
                    to: adjusted.offsetBy(
                        dx: event.keyCode == 123 ? -d : event.keyCode == 124 ? d : 0,
                        dy: event.keyCode == 126 ? -d : event.keyCode == 125 ? d : 0))
            }
        case 1 where !windowMode:
            let last = NSRectFromString(Defaults.string("lastArea"))
            adjust(
                to: last.isEmpty ? CGRect(x: bounds.midX - 200, y: bounds.midY - 150, width: 400, height: 300) : last)
        default: break
        }
    }
    func badge(_ text: String, _ center: CGPoint) {
        let str = NSAttributedString(
            string: text,
            attributes: [
                .foregroundColor: NSColor.white, .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .medium),
            ])
        let size = str.size()
        let x = max(14, min(center.x - size.width / 2, bounds.width - size.width - 14))
        let y = max(12, min(center.y - size.height / 2, bounds.height - size.height - 12))
        let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
        NSColor.black.withAlphaComponent(0.83).setFill()
        NSBezierPath(roundedRect: rect.insetBy(dx: -10, dy: -7), xRadius: 8, yRadius: 8).fill()
        str.draw(at: rect.origin)
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        if let frozen {
            g.paint(frozen, bounds)
        } else {
            g.clear(bounds)
            g.setFillColor(NSColor.black.withAlphaComponent(0.01).cgColor)
            g.fill(bounds)
        }
        let p = point ?? pointer
        var selection = adjusted ?? start.map { CGRect($0, p).integral }
        if windowMode, let w = target {
            let o = CGDisplayBounds(source.screen.displayID).origin
            selection = w.frame.offsetBy(dx: -o.x, dy: -o.y)
        }
        g.saveGState()
        g.addRect(bounds)
        if let selection { g.addRect(selection.intersection(bounds)) }
        g.clip(using: .evenOdd)
        g.setFillColor(NSColor.black.withAlphaComponent(0.38).cgColor)
        g.fill(bounds)
        g.restoreGState()
        if let r = selection {
            if windowMode {
                g.setFillColor(NSColor.systemBlue.withAlphaComponent(0.23).cgColor)
                g.fill(r)
            }
            g.setStrokeColor(NSColor.white.cgColor)
            g.setLineWidth(1.4)
            g.stroke(r)
            let name = windowMode ? (target?.owningApplication?.applicationName ?? "Window") + "   " : ""
            badge(
                "\(name)\(Int(r.width*source.scale)) × \(Int(r.height*source.scale)) px",
                CGPoint(x: r.midX, y: r.minY < 42 ? r.maxY + 23 : r.minY - 23))
        }
        if let adjusted {
            g.setFillColor(NSColor.white.cgColor)
            for corner in adjusted.corners { g.fillEllipse(in: CGRect(origin: corner, size: .zero).expanded(4)) }
            return
        }
        guard bounds.contains(p) || start != nil else { return }
        if start == nil {
            var hint = windowMode ? "Click a window" : "Drag to select   ⌥ to adjust   S for size"
            if action == .scroll {
                hint =
                    Defaults.on("horizontal")
                    ? "Select content, then scroll right slowly" : "Select content, then scroll down slowly"
            }
            let toggle = !windows.isEmpty && [.window, .area, .record].contains(action) ? "   Space ⇄ mode" : ""
            badge(
                "\(action.short)   ·   \(hint)\(toggle)   Esc to cancel", CGPoint(x: bounds.midX, y: bounds.maxY - 65)
            )
        }
        guard !windowMode else { return }
        if Defaults.on("crosshair") {
            g.setStrokeColor(NSColor.white.withAlphaComponent(0.66).cgColor)
            g.setLineWidth(0.5)
            g.move(to: CGPoint(x: p.x, y: 0))
            g.addLine(to: CGPoint(x: p.x, y: bounds.height))
            g.move(to: CGPoint(x: 0, y: p.y))
            g.addLine(to: CGPoint(x: bounds.width, y: p.y))
            g.strokePath()
        }
        if Defaults.on("magnifier"), let frozen {
            let center = p.moved(p.x > bounds.width - 128 ? -69 : 69, p.y > bounds.height - 128 ? -69 : 69)
            let box = CGRect(origin: center, size: .zero).expanded(47)
            g.saveGState()
            g.addEllipse(in: box)
            g.clip()
            g.interpolationQuality = .none
            g.paint(
                frozen,
                CGRect(
                    x: center.x - p.x * 9, y: center.y - p.y * 9, width: bounds.width * 9, height: bounds.height * 9))
            g.setFillColor(NSColor.systemCyan.cgColor)
            g.fill(CGRect(x: center.x - 0.5, y: box.minY, width: 1, height: 94))
            g.fill(CGRect(x: box.minX, y: center.y - 0.5, width: 94, height: 1))
            g.restoreGState()
            g.setStrokeColor(NSColor.white.cgColor)
            g.setLineWidth(2)
            g.strokeEllipse(in: box)
        }
    }
}
