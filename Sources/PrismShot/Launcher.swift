import ServiceManagement
import SwiftUI

struct GlyphButton: View {
    var symbol: String
    var help: String
    var active = false
    var size: CGFloat = 30
    var action: () -> Void
    @State private var hover = false
    init(_ symbol: String, _ help: String, active: Bool = false, size: CGFloat = 30, action: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.active = active
        self.size = size
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.49, weight: .medium))
                .frame(width: size, height: size).contentShape(Rectangle())
                .foregroundStyle(active ? Color.white : Color.primary.opacity(hover ? 1 : 0.83))
                .background(
                    active ? Color.accentColor : .primary.opacity(hover ? 0.10 : 0),
                    in: RoundedRectangle(cornerRadius: 7))
        }.buttonStyle(.plain).help(help).accessibilityLabel(help).onHover { hover = $0 }
    }
}

struct Launcher: View {
    @ObservedObject var keys: Shortcuts
    @AppStorage("delay") var delay = 0
    @AppStorage("moving") var moving = "Area"
    @AppStorage("videoType") var videoType = "MP4"
    @AppStorage("after") var after = "Quick Access"
    @State var hovered: Action?
    let needsAccess = !ScreenAccess.allowed
    let actions: [Action] = [.area, .window, .screen, .scroll, .text, .record]
    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 7) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 32, height: 32)
                Text("PrismShot").font(.system(size: 17, weight: .semibold))
                Spacer()
                GlyphButton("folder", "Open Image or Project") { App.shared.browse() }
                GlyphButton("doc.on.clipboard", "Annotate Clipboard") { App.shared.perform(.clipboard) }
                GlyphButton(Action.history.icon, "Capture History") { App.shared.perform(.history) }
                GlyphButton("gearshape", "Settings") { App.shared.settings() }
                Divider().frame(height: 18).padding(.horizontal, 3)
                GlyphButton("xmark", "Close (Esc)") { App.shared.closePanel() }
            }
            HStack(spacing: 8) {
                ForEach(actions) { a in
                    let active = (hovered ?? .area) == a
                    let record = a == .record
                    let tint: Color =
                        record ? Color(red: 1, green: 0.32, blue: 0.37) : Color(red: 0.33, green: 0.74, blue: 1)
                    Button {
                        App.shared.perform(a)
                    } label: {
                        VStack(spacing: 8) {
                            Image(systemName: a.icon).font(.system(size: 25, weight: .medium)).frame(height: 32)
                                .foregroundStyle(active || record ? tint : Color.white.opacity(0.88))
                            Text(a.short).font(.system(size: 13, weight: .semibold))
                            Text(keys.failed.contains(a) ? "In use" : Shortcut.lookup(a).description)
                                .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity).frame(height: 110)
                            .background(
                                active ? tint.opacity(0.14) : Color.white.opacity(0.055),
                                in: RoundedRectangle(cornerRadius: 14)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14).stroke(
                                    active ? tint.opacity(0.55) : Color.white.opacity(0.08), lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).help(a.name).onHover { hovered = $0 ? a : nil }
                }
            }
            HStack(spacing: 14) {
                Menu {
                    Picker("Self-timer", selection: $delay) {
                        Text("Off").tag(0)
                        ForEach([3, 5, 10], id: \.self) { Text("\($0) seconds").tag($0) }
                    }
                } label: {
                    Label(delay > 0 ? "\(delay)s delay" : "No delay", systemImage: "timer")
                }
                Menu {
                    Picker("After Capture", selection: $after) {
                        ForEach(["Quick Access", "Annotate", "Pin"], id: \.self) { Text($0) }
                    }
                } label: {
                    Label(after, systemImage: "rectangle.stack")
                }
                Spacer()
                Menu {
                    Picker("Record", selection: $moving) {
                        ForEach(["Area", "Screen", "Window"], id: \.self) { Text($0) }
                    }
                    Divider()
                    Picker("Format", selection: $videoType) {
                        Text("MP4").tag("MP4")
                        Text("GIF").tag("GIF")
                    }
                    Divider()
                    Button("Recording Settings…") {
                        Defaults.prefs.set(2, forKey: "settingsTab")
                        App.shared.settings()
                    }
                } label: {
                    Label("\(videoType) · \(moving)", systemImage: "video")
                }
            }.menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
                .font(.system(size: 12, weight: .medium)).padding(.horizontal, 5)
            if needsAccess {
                HStack(spacing: 7) {
                    Image(systemName: "macwindow.badge.plus")
                    Text("Allow screen recording once to capture directly with shortcuts and menus.")
                    Spacer()
                    Button("Enable Access…") {
                        App.shared.manageScreenAccess()
                    }.buttonStyle(.link).foregroundStyle(.cyan)
                }.font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 6)
            }
        }.padding(.horizontal, 22).frame(width: 660, height: needsAccess ? 298 : 260)
            .background(
                LinearGradient(
                    colors: [Color(rgb: 0x293041), Color(rgb: 0x1c1e26)], startPoint: .topLeading,
                    endPoint: .bottomTrailing)
            )
            .clipShape(RoundedRectangle(cornerRadius: 25)).overlay(
                RoundedRectangle(cornerRadius: 25).strokeBorder(.white.opacity(0.2))
            )
            .environment(\.colorScheme, .dark)
    }
}
extension Color {
    init(rgb: Int) { self.init(nsColor: NSColor(rgb: rgb)) }
}

struct Preferences: View {
    @ObservedObject var keys: Shortcuts
    @AppStorage("settingsTab") var tab = 0
    @AppStorage("folder") var folder = ""
    @AppStorage("format") var format = "png"
    @AppStorage("quality") var quality = 0.92
    @AppStorage("retention") var retention = 0
    @AppStorage("size") var size = 260.0
    @AppStorage("position") var position = "Bottom left"
    @AppStorage("after") var after = "Quick Access"
    @AppStorage("moving") var moving = "Area"
    @AppStorage("fps") var fps = 30
    @AppStorage("videoType") var videoType = "MP4"
    @AppStorage("resolution") var resolution = "Retina"
    @State private var permission = ScreenAccess.allowed
    @State private var login = SMAppService.mainApp.status
    func toggle(_ title: String, _ key: String) -> some View {
        PreferenceToggle(title, key)
    }
    func strings(_ title: String, _ binding: Binding<String>, _ values: [String]) -> some View {
        Picker(title, selection: binding) { ForEach(values, id: \.self) { Text($0) } }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(Array(["General", "Capture", "Recording", "Shortcuts"].enumerated()), id: \.offset) {
                    i, item in
                    Button {
                        tab = i
                        keys.cancel()
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: ["gearshape", "viewfinder", "video", "keyboard"][i]).font(.title2)
                                .frame(height: 25)
                            Text(item).font(.system(size: 12, weight: .medium))
                        }.frame(width: 102, height: 55)
                            .foregroundStyle(tab == i ? Color.accentColor : Color.primary)
                            .background(
                                Color.accentColor.opacity(tab == i ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 10)
                            )
                    }.buttonStyle(.plain)
                }
            }.padding(12)
            Divider()
            Form {
                switch tab {
                case 0: general
                case 1: capture
                case 2: recording
                default: shortcuts
                }
            }.formStyle(.grouped)
        }.frame(minWidth: 540, minHeight: 510)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                permission = ScreenAccess.allowed
                login = SMAppService.mainApp.status
            }
            .onDisappear { keys.cancel() }

    }
    @ViewBuilder var general: some View {
        Section("Files") {
            HStack {
                Text("Save to")
                Spacer()
                Text((folder as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(.secondary)
                Button("Choose…") {
                    let p = NSOpenPanel()
                    p.canChooseDirectories = true
                    p.canChooseFiles = false
                    p.canCreateDirectories = true
                    if p.runModal() == .OK, let url = p.url { folder = url.path }
                }
            }
            Picker("Image format", selection: $format) {
                ForEach(["png", "jpg", "heic", "tiff"], id: \.self) { Text($0.uppercased()).tag($0) }
            }
            if ["jpg", "heic"].contains(format) {
                Slider(value: $quality, in: 0.3...1) { Text("Quality   \(Int(quality*100))%") }
            }
            toggle("Automatically save a copy to this folder", "autoSave")
            toggle("Copy each new screenshot to the clipboard", "autoCopy")
            toggle("Recognize text for history search on this Mac", "indexText")
            Picker("Keep local history", selection: $retention) {
                ForEach([1, 3, 7, 14, 30, 0], id: \.self) { n in
                    Text(n == 0 ? "Forever" : "\(n) day\(n == 1 ? "" : "s")").tag(n)
                }
            }
            if retention > 0 {
                Text("Expired captures are deleted at launch. Favorites and exported files are kept.").font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        Section("System") {
            Toggle(
                "Launch at login",
                isOn: Binding(
                    get: { login == .enabled || login == .requiresApproval },
                    set: { enabled in
                        do { try LoginItem.setEnabled(enabled) } catch { App.shared.alert(error) }
                        login = SMAppService.mainApp.status
                    }))
            if login == .requiresApproval {
                Button("Allow PrismShot in Login Items…") { SMAppService.openSystemSettingsLoginItems() }
            }
            HStack {
                Text("Screen access")
                Spacer()
                Text(permission ? "Enabled" : "Setup required").foregroundStyle(.secondary)
                Button(permission ? "Manage…" : "Enable…") {
                    App.shared.manageScreenAccess()
                }
            }
            if !permission {
                Text(
                    "Enable PrismShot under Privacy & Security → Screen & System Audio Recording. Quit and reopen the app if macOS asks."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    @ViewBuilder var capture: some View {
        Section("Screenshots") {
            toggle("Adjust size before capturing", "adjustFirst")
            toggle("Show crosshair", "crosshair")
            toggle("Show magnifier", "magnifier")
            toggle("Stitch horizontally when scrolling right", "horizontal")
            toggle("Include mouse pointer", "cursor")
            toggle("Window shadow", "shadow")
            toggle("Hide desktop icons in direct display captures", "hideIcons")
            toggle("Play sound after capture", "sound")
            strings("After capture", $after, ["Quick Access", "Annotate", "Pin"])
        }
        Section("Quick Access") {
            toggle("Show floating preview", "showOverlay")
            strings("Corner", $position, ["Bottom left", "Bottom right", "Top left", "Top right"])
            Slider(value: $size, in: 210...420, step: 10) { Text("Maximum width   \(Int(size)) pt") }
            Text("Previews stay until dismissed. Hover for actions or press ⌘W over a preview to close it.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onChange(of: position) { App.shared.overlays.reflow() }
        .onChange(of: size) { App.shared.overlays.reflow() }
    }
    @ViewBuilder var recording: some View {
        Section("Video") {
            strings("Source", $moving, ["Area", "Screen", "Window"])
            strings("Format", $videoType, ["MP4", "GIF"])
            if videoType == "GIF" {
                Text("GIFs are silent and stop after 60 seconds. Export is capped at 960 px and 12 fps.").font(
                    .caption)
            }
            strings("Resolution", $resolution, ["Retina", "Standard"])
            Picker("Frame rate", selection: $fps) {
                ForEach([15, 24, 30, 60], id: \.self) { Text("\($0) fps").tag($0) }
            }
            toggle("Show pointer", "videoCursor")
            toggle("Highlight clicks", "clicks")
        }
        Section("Audio") {
            toggle("Record system audio", "audio")
            toggle("Record microphone", "mic")
        }.disabled(videoType == "GIF")
        Section {
            Text(
                "Stop with the recording shortcut or the stop button in the menu bar. Click an MP4 preview to trim, mute, or make a GIF."
            ).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder var shortcuts: some View {
        Section("Global keyboard shortcuts") {
            ForEach(Action.allCases) { action in
                HStack {
                    Label(action.name, systemImage: action.icon)
                    Spacer()
                    if keys.failed.contains(action) { Text("In use").font(.caption).foregroundStyle(.orange) }
                    Button(keys.listening == action ? "Type shortcut…" : Shortcut.lookup(action).description) {
                        keys.listen(action)
                    }
                    .frame(width: 124)
                    Button {
                        keys.assign(action, .off)
                    } label: {
                        Image(systemName: "xmark.circle")
                    }.help("Disable")
                    Button {
                        keys.assign(action, nil)
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }.help("Restore default")
                }
            }
        }
        Text("Click a shortcut and press a new combination with ⌥, ⌃ or ⌘. Press Esc to cancel.").font(.caption)
    }
}

struct PreferenceToggle: View {
    let title: String
    @AppStorage var value: Bool
    init(_ title: String, _ key: String) {
        self.title = title
        self._value = AppStorage(wrappedValue: Defaults.on(key), key)
    }
    var body: some View { Toggle(title, isOn: $value) }
}
