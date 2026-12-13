import SwiftUI

struct Editor: View {
    @ObservedObject var model: EditorModel
    private var current: Tool { model.selected?.tool ?? model.tool }
    let colors = [0xff3b48, 0xff8c24, 0xffda25, 0x35c977, 0x00bbdf, 0x1874f6, 0x804cf5, 0xf246af, 0x17191d, 0xffffff]
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                GlyphButton("arrow.uturn.backward", "Undo (⌘Z)") { model.undo() }.disabled(!model.canUndo)
                GlyphButton("arrow.uturn.forward", "Redo (⇧⌘Z)") { model.redo() }.disabled(!model.canRedo)
                Divider().frame(height: 21).padding(.horizontal, 5)
                ForEach(Tool.allCases) { tool in
                    GlyphButton(
                        tool.icon, "\(tool.label) (\(tool.key.uppercased()))",
                        active: !model.framing && model.tool == tool, size: 32
                    ) { model.choose(tool) }
                }
                Spacer(minLength: 4)
                GlyphButton("text.viewfinder", "Copy Text & QR Codes") {
                    if let image = model.render() {
                        Task { do { try await App.shared.recognize(image) } catch { App.shared.alert(error) } }
                    }
                }
                GlyphButton("square.on.square", "Background", active: model.framing, size: 32) {
                    model.clearSelection()
                    model.framing.toggle()
                    model.fit()
                    model.focus()
                }
            }.padding(.horizontal, 12).frame(height: 54)
            Divider()
            HStack(spacing: 0) {
                CanvasHost(model: model).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.primary.opacity(0.07))
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 17) {
                        if model.framing { backgroundSettings } else { inspector }
                    }.padding(18).frame(width: 222, alignment: .leading)
                }.frame(width: 222)
            }
            Divider()
            footer
        }.frame(minWidth: 845, minHeight: 480)
    }
    var footer: some View {
        HStack(spacing: 8) {
            let size = model.artwork.layout.size
            Text("\(Int(size.width)) × \(Int(size.height)) px").font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary).monospacedDigit()
            Divider().frame(height: 17)
            GlyphButton("minus", "Zoom Out", size: 24) { model.zoom = max(0.2, model.zoom / 1.25) }
            Button(model.zoom == 1 ? "Fit" : "\(Int(model.zoom*100))%") { model.fit() }.frame(width: 55)
            GlyphButton("plus", "Zoom In", size: 24) { model.zoom = min(20, model.zoom * 1.25) }
            Spacer()
            if model.busy { ProgressView().controlSize(.small) }
            Menu {
                Button("Save As…") { model.save(ask: true) }
                Button("Save Editable Project…") { model.save(project: true) }
                Divider()
                Button("Add Image…") { model.choose(.image) }
                Button("Pin Result") {
                    guard let image = model.render() else { return }
                    Task {
                        let clip = Clip("Annotated")
                        do {
                            try await Media.write(image, to: clip.url)
                            try App.shared.library.insert(clip)
                            App.shared.overlays.pin(clip)
                        } catch { App.shared.alert(error) }
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }.menuStyle(.borderlessButton).fixedSize()
            Picker("Format", selection: $model.output) {
                ForEach(["png", "jpg", "heic", "tiff"], id: \.self) { Text($0.uppercased()).tag($0) }
            }.labelsHidden().frame(width: 86)
            Button {
                model.copy()
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
            Button {
                model.save()
            } label: {
                Label("Save", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.borderedProminent).disabled(model.busy).help("Save to the folder in Settings (⌘S)")
        }.padding(.horizontal, 16).frame(height: 52)
    }
    @ViewBuilder var inspector: some View {
        Label(current.label, systemImage: current.icon).font(.headline)
        if current == .crop {
            if let r = model.cropRect { Text("\(Int(r.width)) × \(Int(r.height)) px").monospacedDigit() }
            Text("Drag to crop. Hold Shift for a square.").font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Cancel") { model.choose(.select) }
                Button("Apply Crop") { model.crop() }.buttonStyle(.borderedProminent).disabled(model.cropRect == nil)
            }
        } else if current == .select {
            Text("Click a mark to change it. Drag handles to resize or use arrow keys to nudge.").font(.callout)
                .foregroundStyle(.secondary)
        } else if current == .cover {
            Text(
                "Cover sensitive text with solid black. Share a flattened export. Projects and history retain the original."
            ).font(.callout).foregroundStyle(.secondary)
        } else if current != .image {
            if ![.blur, .pixelate, .spotlight].contains(current) {
                HStack {
                    Text("Color").fontWeight(.medium)
                    Spacer()
                    ColorPicker(
                        "",
                        selection: Binding(
                            get: { Color(rgb: model.color) },
                            set: {
                                model.color = NSColor($0).rgb
                                model.restyle()
                            }), supportsOpacity: false
                    ).labelsHidden()
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 11) {
                    ForEach(colors, id: \.self) { value in
                        Button {
                            model.color = value
                            model.restyle()
                        } label: {
                            Circle().fill(Color(rgb: value)).frame(width: 23, height: 23)
                                .overlay(Circle().stroke(.primary.opacity(0.18)))
                                .overlay(
                                    Circle().stroke(model.color == value ? Color.accentColor : .clear, lineWidth: 2)
                                        .padding(-3))
                        }.buttonStyle(.plain).accessibilityLabel(String(format: "#%06X", value))
                    }
                }
            }
            if ![.fill, .highlighter].contains(current) {
                let label = [.blur, .pixelate].contains(current) ? "Strength" : "Size"
                VStack(spacing: 7) {
                    HStack {
                        Text(label)
                        Spacer()
                        Text("\(Int(model.weight))").foregroundStyle(.secondary).monospacedDigit()
                    }
                    Slider(
                        value: $model.weight, in: 1...32, step: 1,
                        onEditingChanged: { editing in if !editing { model.restyle() } })
                }
            }
            if current == .text {
                Toggle(
                    "Text background",
                    isOn: Binding(
                        get: { model.caption },
                        set: {
                            model.caption = $0
                            model.restyle()
                        }))
                if let mark = model.selected { Button("Edit Text…") { model.text(mark.a, edit: mark) } }
            }
            if [.pixelate, .blur].contains(current) {
                Text("For private information use Redact (D).").font(.caption).foregroundStyle(.secondary)
            }
        }
        if model.selection != nil {
            HStack {
                Button("Duplicate") { model.duplicate() }
                Button("Delete") { model.delete() }
            }
        }
        Divider()
        Text("Image").font(.headline)
        HStack(spacing: 9) {
            GlyphButton("crop", "Crop") { model.choose(.crop) }
            GlyphButton("arrow.up.left.and.arrow.down.right", "Resize") { model.transform("resize") }
            GlyphButton("rotate.right", "Rotate clockwise") { model.transform("rotate") }
            GlyphButton("arrow.left.and.right.righttriangle.left.righttriangle.right", "Flip horizontally") {
                model.transform("flip")
            }
            GlyphButton("photo.badge.plus", "Insert image") { model.choose(.image) }
        }
        Button {
            model.framing = true
            model.clearSelection()
        } label: {
            HStack(spacing: 9) {
                RoundedRectangle(cornerRadius: 5).fill(
                    LinearGradient(
                        colors: [.blue, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing)
                ).frame(width: 24, height: 22)
                Text("Background")
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }.padding(9).background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain)
        Text("Drop an image on the canvas to combine screenshots.").font(.caption).foregroundStyle(.secondary)
    }
    @ViewBuilder var backgroundSettings: some View {
        HStack {
            GlyphButton("chevron.left", "Back", size: 24) { model.framing = false }
            Text("Background").font(.headline)
        }
        let style = model.frameBinding(\.style)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 9) {
            ForEach(FrameStyle.palette.indices, id: \.self) { i in
                Button {
                    style.wrappedValue = i
                } label: {
                    RoundedRectangle(cornerRadius: 8).fill(
                        LinearGradient(
                            colors: FrameStyle.palette[i].map { Color(rgb: $0) }, startPoint: .topLeading,
                            endPoint: .bottomTrailing)
                    )
                    .frame(height: 42).overlay(
                        RoundedRectangle(cornerRadius: 10).stroke(
                            style.wrappedValue == i ? Color.accentColor : .primary.opacity(0.1), lineWidth: 2
                        ).padding(-2))
                }.buttonStyle(.plain).accessibilityLabel("Gradient \(i+1)")
            }
        }
        HStack {
            Button("None") { style.wrappedValue = -1 }
            Spacer()
            ColorPicker(
                "Custom",
                selection: Binding(
                    get: { Color(rgb: model.artwork.frame.customColor) },
                    set: {
                        model.checkpoint()
                        model.artwork.frame.customColor = NSColor($0).rgb
                        model.artwork.frame.style = 99
                    }), supportsOpacity: false)
        }
        if style.wrappedValue >= 0 {
            Divider()
            Picker("Ratio", selection: model.frameBinding(\.aspect)) {
                Text("Auto").tag(0.0)
                Text("1:1").tag(1.0)
                Text("16:9").tag(16.0 / 9)
                Text("4:3").tag(4.0 / 3)
                Text("4:5").tag(0.8)
                Text("9:16").tag(9.0 / 16)
            }
            Text("Padding   \(Int(model.artwork.frame.padding))%")
            Slider(value: model.frameBinding(\.padding), in: 0...40, step: 1)
            Text("Corner radius   \(Int(model.artwork.frame.radius))%")
            Slider(value: model.frameBinding(\.radius), in: 0...20, step: 1)
            Toggle("Drop shadow", isOn: model.frameBinding(\.shadow))
            Button("Save Style") {
                Defaults.prefs.set(try? JSONEncoder().encode(model.artwork.frame), forKey: "framePreset")
                App.shared.toast("Style saved")
            }
        }
        if let data = Defaults.prefs.data(forKey: "framePreset"),
            let preset = try? JSONDecoder().decode(FrameStyle.self, from: data)
        {
            Button("Use Saved Style") {
                model.checkpoint()
                model.artwork.frame = preset
            }
        }
    }
}
