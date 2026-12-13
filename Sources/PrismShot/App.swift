import Carbon.HIToolbox
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers

@main @MainActor final class App: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    static let shared = App()
    static func main() {
        let application = NSApplication.shared
        application.delegate = shared
        application.run()
    }
    let library = Library()
    let keys = Shortcuts()
    let selector = AreaSelector()
    let overlays = Overlays()
    private var status: NSStatusItem!
    private var windows = [String: NSWindow]()
    private var panel: KeyPanel?
    private var toastWindow: KeyPanel?
    private var motion: Motion?
    private var capturing = false
    private var countdown: KeyPanel?
    private var cancelled = false
    private var openedFile = false
    private var previous: NSRunningApplication?
    func applicationWillFinishLaunching(_ notification: Notification) {
        Defaults.register()
        NSApp.setActivationPolicy(.accessory)
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "PrismShot")
        status.button?.imagePosition = .imageLeading
        status.button?.toolTip = "PrismShot"
        let menu = NSMenu()
        menu.autoenablesItems = true
        menu.delegate = self
        status.menu = menu
        mainMenu()
        do { try library.load() } catch { alert(error) }
        keys.setup()
        LoginItem.configureOnFirstLaunch()
        NotificationCenter.default.addObserver(
            self, selector: #selector(displaysChanged), name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.keys.listening == nil, NSApp.modalWindow == nil else { return event }
            let modifiers = Shortcut.flags(event.modifierFlags)
            if modifiers == cmdKey && event.keyCode == kVK_ANSI_W && self.overlays.dismissHovered() {
                return nil
            }
            guard modifiers != 0 else { return event }
            if let action = Action.allCases.first(where: { item in
                let key = Shortcut.lookup(item)
                return key.flags == modifiers && key.code == event.keyCode && !self.keys.failed.contains(item)
            }) {
                if !event.isARepeat { self.perform(action) }
                return nil
            }
            return event
        }
        if !openedFile && !CommandLine.arguments.contains("--background") && !LoginItem.isLoginLaunch {
            showPanel()
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if motion == nil && !capturing { showPanel() }
        return true
    }
    func application(_ sender: NSApplication, open urls: [URL]) {
        openedFile = true
        for url in urls { openImage(url) }
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let motion {
            motion.stop()
            toast("Finishing capture. Quit again when it’s saved.")
            return .terminateCancel
        }
        for window in windows.values where window.isDocumentEdited {
            if !confirmDiscard() { return .terminateCancel }
        }
        return .terminateNow
    }
    private func mainMenu() {
        let bar = NSMenu()
        let application = NSMenu()
        bar.addItem(withTitle: "PrismShot", action: nil, keyEquivalent: "").submenu = application
        application.addItem(withTitle: "Settings…", action: #selector(settings), keyEquivalent: ",").target = self
        application.addItem(.separator())
        application.addItem(
            withTitle: "Quit PrismShot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = NSMenu()
        bar.addItem(withTitle: "File", action: nil, keyEquivalent: "").submenu = file
        file.addItem(withTitle: "Open…", action: #selector(browse), keyEquivalent: "o").target = self
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let capture = NSMenu()
        bar.addItem(withTitle: "Capture", action: nil, keyEquivalent: "").submenu = capture
        capture.delegate = self
        let edit = NSMenu()
        bar.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        for (label, key, selector) in [
            ("Undo", "z", "undo:"), ("Redo", "Z", "redo:"), ("Cut", "x", "cut:"), ("Copy", "c", "copy:"),
            ("Paste", "v", "paste:"), ("Select All", "a", "selectAll:"),
        ] {
            edit.addItem(withTitle: label, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        NSApp.mainMenu = bar
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ label: String, _ icon: String, _ action: Selector) -> NSMenuItem {
            let row = menu.addItem(withTitle: label, action: action, keyEquivalent: "")
            row.target = self
            row.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
            return row
        }
        if motion != nil || capturing {
            _ = add(motion == nil ? "Cancel Capture" : "Stop & Save", "stop.fill", #selector(stop))
            menu.addItem(.separator())
        }
        for action in Action.allCases {
            if [.area, .record, .history, .clipboard].contains(action) { menu.addItem(.separator()) }
            let shortcut = Shortcut.lookup(action)
            let row = add(action.name, action.icon, #selector(chosen(_:)))
            row.representedObject = action
            if shortcut != .off && !keys.failed.contains(action) {
                let paragraph = NSMutableParagraphStyle()
                paragraph.tabStops = [NSTextTab(textAlignment: .right, location: 235)]
                let str = NSMutableAttributedString(
                    string: action.name + "\t", attributes: [.paragraphStyle: paragraph])
                str.append(
                    NSAttributedString(
                        string: shortcut.description,
                        attributes: [.foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: paragraph]))
                row.attributedTitle = str
            }
        }
        _ = add("Open Image or Project…", "folder", #selector(browse))
        if overlays.hasPreviews {
            _ = add("Dismiss All Previews", "rectangle.stack.badge.minus", #selector(dismissPreviews))
        }
        if overlays.pins.values.contains(where: { $0.ignoresMouseEvents }) {
            _ = add("Unlock Pins", "lock.open", #selector(unlockPins))
        }
        if !overlays.pins.isEmpty { _ = add("Unpin All", "pin.slash", #selector(unpinAll)) }
        menu.addItem(.separator())
        _ = add("Settings…", "gearshape", #selector(settings))
        _ = add("Quit PrismShot", "power", #selector(quit))
    }
    @objc private func displaysChanged() { overlays.reflow() }
    @objc private func dismissPreviews() { overlays.dismissAll() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func unlockPins() { overlays.unlockAll() }
    @objc private func unpinAll() { overlays.unpinAll() }
    @objc private func chosen(_ sender: NSMenuItem) {
        if let action = sender.representedObject as? Action { perform(action) }
    }
    func closePanel() {
        panel?.orderOut(nil)
        panel = nil
    }
    private func activate() {
        if let front = NSWorkspace.shared.frontmostApplication,
            front.processIdentifier != ProcessInfo.processInfo.processIdentifier
        {
            previous = front
        }
        NSApp.activate(ignoringOtherApps: true)
    }
    func showPanel() {
        guard !capturing, motion == nil else { return }
        closePanel()
        let screen = NSScreen.pointer.visibleFrame
        let size = CGSize(width: 660, height: ScreenAccess.allowed ? 260 : 298)
        let frame = CGRect(
            x: screen.midX - size.width / 2, y: screen.midY - size.height / 2 + 40, width: size.width,
            height: size.height)
        let p = KeyPanel(frame)
        p.onEscape = { [weak self] in self?.closePanel() }
        p.contentView = NSHostingView(rootView: Launcher(keys: keys))
        p.delegate = self
        panel = p
        activate()
        p.makeKeyAndOrderFront(nil)
    }
    func display<V: View>(_ id: String, title: String, size: CGSize, view: V) -> NSWindow {
        closePanel()
        activate()
        if let w = windows[id] {
            w.makeKeyAndOrderFront(nil)
            return w
        }
        let f = NSScreen.pointer.visibleFrame
        let r = CGRect(
            x: f.midX - min(size.width, f.width) / 2, y: f.midY - min(size.height, f.height) / 2,
            width: min(size.width, f.width), height: min(size.height, f.height))
        let w = NSWindow(
            contentRect: r, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered,
            defer: false)
        w.title = title
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: view)
        w.setContentSize(r.size)
        w.setFrameOrigin(r.origin)
        w.delegate = self
        windows[id] = w
        w.makeKeyAndOrderFront(nil)
        return w
    }
    func windowDidResignKey(_ notification: Notification) {
        if let w = notification.object as? NSWindow, w === windows["settings"] { keys.cancel() }
    }
    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow else { return }
        windows = windows.filter { $0.value !== w }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { !sender.isDocumentEdited || confirmDiscard() }
    private func confirmDiscard() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Discard unsaved edits?"
        alert.informativeText = "Save or copy your work first if you want to keep your changes."
        alert.addButton(withTitle: "Keep Editing")
        alert.addButton(withTitle: "Discard")
        return alert.runModal() == .alertSecondButtonReturn
    }
    func manageScreenAccess() {
        closePanel()
        if ScreenAccess.allowed {
            ScreenAccess.openSettings()
        } else if ScreenAccess.prepare() {
            toast("Screen access enabled")
        }
    }

    @objc func settings() {
        _ = display(
            "settings", title: "PrismShot Settings", size: CGSize(width: 580, height: 575),
            view: Preferences(keys: keys))
    }
    @objc func browse() {
        closePanel()
        activate()
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image, UTType(exportedAs: "local.prismshot.project")]
        p.allowsMultipleSelection = true
        if p.runModal() == .OK { p.urls.forEach(openImage) }
    }
    func openImage(_ url: URL) {
        do {
            if url.pathExtension == "prismshot" {
                edit(try .openProject(Data(contentsOf: url)), title: url.lastPathComponent)
            } else if let image = Media.decode(url) {
                edit(Artwork(base: image), title: url.lastPathComponent)
            } else {
                throw Failure("Can’t open this image. Check the file or try a smaller image.")
            }
        } catch { alert(error) }
    }
    func edit(_ artwork: Artwork, title: String) {
        let model = EditorModel(artwork, title: title)
        let w = display(
            UUID().uuidString, title: title, size: CGSize(width: 1130, height: 765), view: Editor(model: model))
        model.window = w
        w.minSize = CGSize(width: 860, height: 540)
        w.titlebarSeparatorStyle = .line
    }
    func open(_ clip: Clip) {
        if clip.isVideo {
            _ = display(
                clip.id.uuidString, title: clip.title, size: CGSize(width: 880, height: 630),
                view: VideoView(clip: clip))
        } else if clip.isGIF {
            NSWorkspace.shared.open(clip.url)
        } else if let image = Media.decode(clip.url) {
            edit(Artwork(base: image), title: clip.title)
        } else {
            alert(Failure("This capture is unavailable."))
        }
    }
    func alert(_ error: Error) {
        if error is CancellationError { return }
        activate()
        let a = NSAlert()
        a.messageText = "PrismShot"
        a.informativeText = error.localizedDescription
        a.addButton(withTitle: "OK")
        a.runModal()
    }
    func toast(_ message: String) {
        toastWindow?.orderOut(nil)
        let f = NSScreen.pointer.visibleFrame
        let p = KeyPanel(CGRect(x: f.midX - 220, y: f.minY + 80, width: 440, height: 60), passive: true)
        p.contentView = NSHostingView(
            rootView: Text(message).fontWeight(.medium).padding(.vertical, 12).padding(.horizontal, 20)
                .background(.ultraThickMaterial, in: Capsule()).environment(\.colorScheme, .dark).frame(
                    width: 440, height: 60))
        p.ignoresMouseEvents = true
        toastWindow = p
        p.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.1) { [weak self, weak p] in
            p?.orderOut(nil)
            if self?.toastWindow === p { self?.toastWindow = nil }
        }
    }
}

extension App {
    func perform(_ action: Action) {
        if motion != nil {
            stop()
            return
        }
        guard !capturing else { return }
        closePanel()
        switch action {
        case .panel: showPanel()
        case .history:
            _ = display(
                "history", title: "Capture History", size: CGSize(width: 910, height: 640),
                view: History(library: library))
        case .restore:
            if let clip = library.clips.first { overlays.show(clip) } else { toast("No recent captures") }
        case .clipboard:
            if let image = NSImage(pasteboard: .general)?.pixels {
                edit(Artwork(base: image), title: "Clipboard")
            } else {
                toast("Copy an image first")
            }
        default:
            guard ScreenAccess.prepare() else { return }
            capturing = true
            cancelled = false
            let screen = NSScreen.pointer
            if !NSApp.isActive {
                previous = NSWorkspace.shared.frontmostApplication
            } else if NSApp.keyWindow == nil {
                previous?.activate()
            }
            overlays.hideForCapture()
            toastWindow?.orderOut(nil)
            Task {
                defer { resetCapture() }
                do {
                    try await delay()
                    try await capture(action, screen: screen)
                } catch {
                    alert(error)
                }
            }
        }
    }
    private func resetCapture() {
        capturing = false
        if motion == nil {
            overlays.restoreAfterCapture()
            status.button?.title = ""
            status.button?.image = NSImage(
                systemSymbolName: "camera.viewfinder", accessibilityDescription: "PrismShot")
        }
    }
    @objc func stop() {
        if let motion {
            motion.stop()
            return
        }
        cancelled = true
        selector.complete(nil)
        countdown?.orderOut(nil)
    }
    private func delay() async throws {
        let seconds = Defaults.int("delay")
        if seconds > 0 {
            let screen = NSScreen.pointer.visibleFrame
            let p = KeyPanel(
                CGRect(x: screen.midX - 105, y: screen.maxY - 104, width: 210, height: 58), passive: true)
            countdown = p
            defer {
                p.orderOut(nil)
                countdown = nil
            }
            for n in (1...seconds).reversed() {
                p.contentView = NSHostingView(
                    rootView: HStack(spacing: 16) {
                        Image(systemName: "timer")
                        Text("Capture in \(n)s").fontWeight(.semibold)
                        Button {
                            self.stop()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }.buttonStyle(.plain)
                    }.padding().background(.regularMaterial, in: Capsule()))
                p.orderFrontRegardless()
                try await Task.sleep(for: .seconds(1))
                if cancelled { throw CancellationError() }
            }
        }
        if cancelled { throw CancellationError() }
    }
    private func capture(_ action: Action, screen: NSScreen) async throws {
        let video = action == .record
        let window = action == .window || (video && Defaults.string("moving") == "Window")
        let region = [.area, .scroll, .text].contains(action) || (video && Defaults.string("moving") == "Area")
        let (sources, windows) = try await Source.screens()
        if cancelled { throw CancellationError() }
        guard var source = sources.first(where: { $0.screen == screen }) ?? sources.first else {
            throw Failure("No screen available.")
        }
        var frozen: CGImage?
        if region || window {
            (source, frozen) = try await selector.choose(sources, windows: windows, action: action, window: window)
            previous?.activate()
            if let rect = source.rect {
                Defaults.prefs.set(NSStringFromRect(rect), forKey: "lastArea")
                Defaults.prefs.set(Int(source.screen.displayID), forKey: "lastDisplay")
            }
        } else if action == .last {
            let last = NSRectFromString(Defaults.string("lastArea"))
            guard let match = sources.first(where: { $0.screen.displayID == Defaults.int("lastDisplay") }),
                !last.isEmpty, CGRect(origin: .zero, size: match.screen.frame.size).contains(last)
            else {
                throw Failure("Select an area on this display first.")
            }
            source = match
            source.rect = last
        }
        if cancelled { throw CancellationError() }
        if video || action == .scroll {
            try await Task.sleep(for: .milliseconds(190))
            if cancelled { throw CancellationError() }
            let session = Motion()
            if action == .scroll { status.button?.title = " Finish Scroll" }
            session.tick = { [weak self] time in self?.status.button?.title = " \(time)" }
            session.onResult = { [weak self] result in
                guard let self else { return }
                self.motion = nil
                self.resetCapture()
                do { try self.accept(result.get()) } catch { self.alert(error) }
            }
            status.button?.image = NSImage(
                systemSymbolName: "stop.circle.fill", accessibilityDescription: "Stop Capture")
            motion = session
            if video {
                do { try await session.record(source) } catch {
                    motion = nil
                    throw error
                }
            } else {
                session.scroll(source)
            }
            return
        }
        let image: CGImage
        if let frozen { image = frozen } else { image = try await source.still() }
        if cancelled { throw CancellationError() }
        if action == .text {
            try await recognize(image)
            return
        }
        let clip = Clip(source.window ? "Window" : source.rect == nil ? "Screen" : "Area")
        try await Media.write(image, to: clip.url)
        try accept(clip, screen: source.screen)
    }
    func accept(_ clip: Clip, screen: NSScreen? = nil) throws {
        try library.insert(clip)
        if Defaults.on("sound") { NSSound(named: "Tink")?.play() }
        if !clip.moving && Defaults.on("autoCopy") {
            do { try Media.copyScreenshot(clip.url) } catch { toast("Couldn’t copy screenshot to clipboard") }
        }
        if Defaults.on("autoSave") { save(clip) }
        if Defaults.on("showOverlay") { overlays.show(clip, screen: screen) }
        if !clip.moving {
            if Defaults.on("indexText") {
                Task {
                    guard let image = Media.decode(clip.url, maxSize: 4096),
                        let text = try? await Media.readText(image),
                        var current = library.clips.first(where: { $0.id == clip.id })
                    else { return }
                    current.text = text
                    try? library.change(current)
                }
            }
            switch Defaults.string("after") {
            case "Annotate": open(clip)
            case "Pin": overlays.pin(clip)
            default: break
            }
        }
    }
    func recognize(_ image: CGImage, clip: Clip? = nil) async throws {
        toast("Reading text and codes…")
        let text = try await Media.readText(image)
        guard !text.isEmpty else {
            toast("No text or codes found")
            return
        }
        if var current = library.clips.first(where: { $0.id == clip?.id }) {
            current.text = text
            try library.change(current)
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        toast("Copied \(text.count) characters")
    }
    func read(_ clip: Clip) {
        guard let image = Media.decode(clip.url) else { return }
        Task { do { try await recognize(image, clip: clip) } catch { alert(error) } }
    }
    func copy(_ image: CGImage, quiet: Bool = false) {
        let board = NSPasteboard.general
        board.clearContents()
        board.writeObjects([image.nsImage])
        if !quiet { toast("Image copied") }
    }
    func copy(_ clip: Clip, quiet: Bool = false) {
        if clip.moving {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([clip.url as NSURL])
            if !quiet { toast("File copied") }
        } else if let image = Media.decode(clip.url) {
            copy(image, quiet: quiet)
        }
    }
    func exportURL(_ title: String, ext: String, ask: Bool) throws -> URL? {
        let folder = Defaults.folder
        if ask {
            activate()
            let p = NSSavePanel()
            p.nameFieldStringValue = title + "." + ext
            p.directoryURL = folder
            if let type = UTType(filenameExtension: ext) { p.allowedContentTypes = [type] }
            return p.runModal() == .OK ? p.url : nil
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return Media.unique(folder, name: title, ext: ext)
    }
    func save(_ clip: Clip, ask: Bool = false) {
        Task {
            do {
                let format = clip.moving ? clip.ext : Defaults.string("format")
                guard let url = try exportURL(clip.title, ext: format, ask: ask) else { return }
                if clip.ext == format {
                    if url == clip.url { return }
                    let temp = url.deletingLastPathComponent().appendingPathComponent("." + UUID().uuidString)
                    try await Task.detached {
                        let fm = FileManager.default
                        try fm.copyItem(at: clip.url, to: temp)
                        defer { try? fm.removeItem(at: temp) }
                        if ask && fm.fileExists(atPath: url.path) {
                            _ = try fm.replaceItemAt(url, withItemAt: temp)
                        } else {
                            try fm.moveItem(at: temp, to: url)
                        }
                    }.value
                } else if let image = Media.decode(clip.url) {
                    try await Media.write(image, to: url)
                } else {
                    throw Failure("The image is missing.")
                }
                toast("Saved  \(url.lastPathComponent)")
            } catch { alert(error) }
        }
    }
}
