import AppKit

// Capture coordinates are in display points, but the controls use output pixels.
@MainActor final class PrecisionBar: NSVisualEffectView, NSTextFieldDelegate {
    let widthField = NSTextField()
    let heightField = NSTextField()
    let chain = NSButton()
    weak var selector: SelectionView?
    private(set) var ratio: CGFloat?
    private var updating = false
    init(parent: SelectionView) {
        super.init(frame: CGRect(x: 0, y: 0, width: 374, height: 46))
        selector = parent
        material = .hudWindow
        blendingMode = .withinWindow
        state = .active
        appearance = NSAppearance(named: .darkAqua)
        wantsLayer = true
        layer?.cornerRadius = 13
        layer?.masksToBounds = true
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 7
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        for field in [widthField, heightField] {
            field.alignment = .center
            field.bezelStyle = .roundedBezel
            field.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            field.widthAnchor.constraint(equalToConstant: 60).isActive = true
            field.delegate = self
            field.target = self
            field.action = #selector(commit)
        }
        widthField.nextKeyView = heightField
        heightField.nextKeyView = widthField
        widthField.setAccessibilityLabel("Width in pixels")
        heightField.setAccessibilityLabel("Height in pixels")
        let ok = NSButton(
            title: parent.action == .record ? "Record" : "Capture", target: self, action: #selector(commit))
        ok.keyEquivalent = "\r"
        ok.bezelStyle = .rounded
        let close = NSButton(
            image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "Cancel")!, target: self,
            action: #selector(cancel))
        close.isBordered = false
        chain.isBordered = false
        chain.target = self
        chain.action = #selector(lockAspect)
        chain.image = NSImage(systemSymbolName: "lock.open", accessibilityDescription: "Lock aspect ratio")
        chain.toolTip = "Lock aspect ratio"
        let label = NSTextField(labelWithString: "px")
        label.textColor = .secondaryLabelColor
        for element in [widthField, NSTextField(labelWithString: "×"), heightField, label, chain, ok, close]
            as [NSView]
        {
            stack.addArrangedSubview(element)
        }
    }
    required init?(coder: NSCoder) { nil }
    @objc func commit() {
        guard widthField.integerValue >= 2, heightField.integerValue >= 2 else {
            NSSound.beep()
            return
        }
        selector?.acceptAdjusted()
    }
    @objc func cancel() { selector?.finish?(nil) }
    @objc func lockAspect() {
        if ratio != nil { ratio = nil } else if let r = selector?.adjusted { ratio = r.width / r.height }
        chain.image = NSImage(
            systemSymbolName: ratio == nil ? "lock.open" : "lock.fill", accessibilityDescription: "Lock aspect ratio")
        selector?.window?.makeFirstResponder(selector)
    }
    func controlTextDidChange(_ obj: Notification) {
        guard !updating, let parent = selector, let old = parent.adjusted,
            let edited = obj.object as? NSTextField
        else { return }
        let density = parent.source.scale
        var w = CGFloat(widthField.integerValue) / density
        var h = CGFloat(heightField.integerValue) / density
        if let ratio {
            if edited === widthField {
                h = round(w / ratio * density) / density
            } else {
                w = round(h * ratio * density) / density
            }
        }
        if w > 0 && h > 0 {
            parent.adjust(to: CGRect(origin: old.origin, size: CGSize(width: w, height: h)), editing: edited)
        }
    }
    func refresh(_ r: CGRect, editing: NSTextField?) {
        guard let parent = selector else { return }
        updating = true
        defer { updating = false }
        if editing !== widthField { widthField.integerValue = Int(round(r.width * parent.source.scale)) }
        if editing !== heightField { heightField.integerValue = Int(round(r.height * parent.source.scale)) }
        guard editing == nil else { return }
        let x = min(parent.bounds.maxX - frame.width - 10, max(10, r.midX - frame.width / 2))
        let y = r.maxY + 66 < parent.bounds.maxY ? r.maxY + 10 : max(10, r.minY - 57)
        setFrameOrigin(CGPoint(x: x, y: y))
    }
}

extension SelectionView {
    func adjust(to requested: CGRect, editing: NSTextField? = nil) {
        let w = max(2, min(bounds.width, requested.width))
        let h = max(2, min(bounds.height, requested.height))
        let r = CGRect(
            x: max(0, min(requested.minX, bounds.maxX - w)),
            y: max(0, min(requested.minY, bounds.maxY - h)), width: w, height: h)
        adjusted = r
        if bar == nil {
            let controls = PrecisionBar(parent: self)
            addSubview(controls)
            bar = controls
        }
        bar?.refresh(r, editing: editing)
        needsDisplay = true
    }
    func acceptAdjusted() {
        if let adjusted { submit(adjusted) }
    }
    func submit(_ rect: CGRect) {
        var selected = source!
        selected.rect = rect
        guard let frozen else {
            finish?((selected, nil))
            return
        }
        let pixel = rect.applying(
            CGAffineTransform(
                scaleX: CGFloat(frozen.width) / bounds.width,
                y: CGFloat(frozen.height) / bounds.height))
        guard let image = frozen.cropping(to: pixel) else {
            NSSound.beep()
            return
        }
        finish?((selected, image))
    }
}
