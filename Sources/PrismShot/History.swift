import SwiftUI
import UniformTypeIdentifiers

struct ClipOptions: View {
    let clip: Clip
    var close: () -> Void = {}
    var body: some View {
        Button(clip.moving ? "Open" : "Annotate") {
            close()
            App.shared.open(clip)
        }
        Button("Copy") { App.shared.copy(clip) }
        Button("Save") { App.shared.save(clip) }
        Button("Save As…") { App.shared.save(clip, ask: true) }
        if !clip.moving {
            Button("Copy Text & QR Codes") { App.shared.read(clip) }
            Button("Pin to Screen") {
                close()
                App.shared.overlays.pin(clip)
            }
        }
        Divider()
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([clip.url]) }
        Button("Move to Trash", role: .destructive) {
            do {
                try App.shared.library.trash(clip)
                App.shared.overlays.dismiss(clip)
                close()
            } catch { App.shared.alert(error) }
        }
    }
}

struct History: View {
    @ObservedObject var library: Library
    @State private var query = ""
    @State private var filter = "All"
    var clips: [Clip] {
        library.clips.filter {
            (filter == "All" || (filter == "Images" && !$0.moving) || (filter == "Recordings" && $0.moving)
                || (filter == "Favorites" && $0.favorite))
                && (query.isEmpty || ($0.title + " " + $0.text).localizedCaseInsensitiveContains(query))
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Picker("Filter", selection: $filter) {
                    ForEach(["All", "Images", "Recordings", "Favorites"], id: \.self) { Text($0) }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Name or recognized text", text: $query).textFieldStyle(.plain)
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 9).padding(.vertical, 6).frame(maxWidth: 260).background(
                    .quaternary, in: RoundedRectangle(cornerRadius: 8))
                GlyphButton("camera.viewfinder", "Capture") { App.shared.showPanel() }
            }.padding(16)
            Divider()
            if clips.isEmpty {
                ContentUnavailableView {
                    Label(library.clips.isEmpty ? "No captures yet" : "No matches", systemImage: "photo.stack")
                } description: {
                    Text(
                        library.clips.isEmpty
                            ? "Take a screenshot or record your screen to see it here."
                            : "Try another search or filter.")
                } actions: {
                    Button("New Capture") { App.shared.showPanel() }
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 208, maximum: 340), spacing: 16)], spacing: 20) {
                        ForEach(clips) { clip in HistoryCard(clip: clip) }
                    }.padding(20)
                }.background(Color(nsColor: .controlBackgroundColor).opacity(0.50))
            }
            Divider()
            HStack {
                Text("\(clips.count) capture\(clips.count == 1 ? "" : "s")")
                Spacer()
                Text("Drag to share   ·   Right-click for options").foregroundStyle(.secondary)
            }.font(.caption).padding(.horizontal, 18).frame(height: 32)
        }.frame(minWidth: 690, minHeight: 410)
    }
}
struct HistoryCard: View {
    let clip: Clip
    @State var hover = false
    func change(_ action: (inout Clip) -> Void) {
        var c = clip
        action(&c)
        do { try App.shared.library.change(c) } catch { App.shared.alert(error) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Thumbnail(clip: clip).padding(8).frame(maxWidth: .infinity).frame(height: 142)
                .background(.black.opacity(0.055))
                .contentShape(Rectangle()).onTapGesture { App.shared.open(clip) }
                .onDrag { NSItemProvider(contentsOf: clip.url)! }
            Divider()
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(clip.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    Text(clip.created.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(
                        .secondary)
                }
                Spacer(minLength: 0)
                GlyphButton(clip.favorite ? "star.fill" : "star", "Keep in Favorites", size: 24) {
                    change { $0.favorite.toggle() }
                }
                .foregroundStyle(clip.favorite ? .yellow : .secondary)
                Menu {
                    options
                } label: {
                    Image(systemName: "ellipsis.circle")
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }.padding(10)
        }.background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12).strokeBorder(hover ? Color.accentColor : .primary.opacity(0.1))
            ).shadow(color: .black.opacity(0.06), radius: 4, y: 2)
            .onHover { hover = $0 }.contextMenu { options }
    }
    @ViewBuilder var options: some View {
        Button("Rename…") {
            let a = NSAlert()
            a.messageText = "Rename capture"
            let field = NSTextField(string: clip.title)
            field.frame = CGRect(x: 0, y: 0, width: 300, height: 24)
            a.accessoryView = field
            a.addButton(withTitle: "Rename")
            a.addButton(withTitle: "Cancel")
            a.window.initialFirstResponder = field
            if a.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty {
                change { $0.title = field.stringValue }
            }
        }
        ClipOptions(clip: clip)
    }
}

extension Overlays {
    func pin(_ clip: Clip) {
        guard let image = Media.decode(clip.url) else { return }
        let f = NSScreen.pointer.visibleFrame
        let factor = min(
            1 / NSScreen.pointer.backingScaleFactor, f.width * 0.7 / image.size.width,
            f.height * 0.7 / image.size.height)
        let size = CGSize(width: max(94, image.size.width * factor), height: max(64, image.size.height * factor))
        let p = KeyPanel(
            CGRect(x: f.midX - size.width / 2, y: f.midY - size.height / 2, width: size.width, height: size.height),
            passive: true)
        let id = UUID()
        let close = { [weak self] in
            self?.pins.removeValue(forKey: id)?.orderOut(nil)
            return
        }
        p.styleMask.insert(.resizable)
        p.contentAspectRatio = image.size
        p.minSize = CGSize(width: 60, height: 42)
        p.contentView = NSHostingView(
            rootView: PinView(
                clip: clip, image: image, close: close,
                setOpacity: { [weak p] in p?.alphaValue = $0 },
                lock: { [weak p] in
                    p?.ignoresMouseEvents = true
                    App.shared.toast("Locked. Use Unlock Pins in the menu bar.")
                }))
        p.onEscape = close
        pins[id] = p
        p.orderFrontRegardless()
    }
    func unlockAll() {
        pins.values.forEach {
            $0.ignoresMouseEvents = false
            $0.orderFrontRegardless()
        }
    }
    func unpinAll() {
        pins.values.forEach { $0.orderOut(nil) }
        pins.removeAll()
    }
}
struct PinView: View {
    let clip: Clip
    let image: CGImage
    let close: () -> Void
    let setOpacity: (CGFloat) -> Void
    let lock: () -> Void
    @State var hover = false
    @State var opacity: CGFloat = 1
    var body: some View {
        Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(WindowDragGesture())
            .overlay(alignment: .topLeading) {
                if hover {
                    HStack(spacing: 1) {
                        GlyphButton("xmark", "Unpin", size: 25, action: close)
                        GlyphButton("doc.on.doc", "Copy", size: 25) { App.shared.copy(clip) }
                        GlyphButton("lock", "Click through", size: 25, action: lock)
                        Slider(value: $opacity, in: 0.15...1).frame(width: 66).controlSize(.small).onChange(
                            of: opacity
                        ) { _, v in setOpacity(v) }
                    }.padding(4).background(.ultraThickMaterial, in: Capsule()).padding(6)
                }
            }.onHover { hover = $0 }.contextMenu {
                Button("Unpin", action: close)
                ClipOptions(clip: clip, close: close)
            }
    }
}
