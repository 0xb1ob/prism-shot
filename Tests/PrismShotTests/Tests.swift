import AVFoundation
import ScreenCaptureKit
import XCTest

@testable import PrismShot

final class Tests: XCTestCase {
    private func bitmap(_ width: Int = 360, _ height: Int = 900) throws -> CGImage {
        try XCTUnwrap(
            Artwork.bitmap(CGSize(width: width, height: height)) { g in
                for row in 0..<height {
                    g.setFillColor(NSColor(rgb: ((row * 1_728_277 + 534561) % 0xffffff)).cgColor)
                    g.fill(CGRect(x: 0, y: row, width: width, height: 1))
                }
            })
    }
    func testQRReading() async throws {
        let payload = "PrismShot offline test"
        let generator = try XCTUnwrap(CIFilter(name: "CIQRCodeGenerator"))
        generator.setValue(Data(payload.utf8), forKey: "inputMessage")
        let output = try XCTUnwrap(generator.outputImage).transformed(by: .init(scaleX: 12, y: 12))
        let code = try XCTUnwrap(CIContext().createCGImage(output, from: output.extent))
        let image = try XCTUnwrap(
            Artwork.bitmap(CGSize(width: 500, height: 500)) { g in
                g.setFillColor(NSColor.white.cgColor)
                g.fill(CGRect(x: 0, y: 0, width: 500, height: 500))
                g.paint(code, CGRect(origin: CGPoint(x: 50, y: 50), size: code.size))
            })
        let recognized = try await Media.readText(image)
        XCTAssertTrue(recognized.contains(payload))
    }

    func testShortcuts() {
        XCTAssertEqual(Set(Tool.allCases.map(\.key)).count, Tool.allCases.count)
        let actions: [Action] = [.last, .window, .screen, .area, .panel, .text, .record, .history, .scroll]
        let keys = actions.map(Shortcut.standard)
        XCTAssertEqual(Set(keys.map(\.code)).count, actions.count)
        for (i, key) in keys.enumerated() {
            XCTAssertEqual(key.flags, Shortcut.flags([.command, .shift]))
            XCTAssertEqual(key.description, "⇧⌘\(i + 1)")
        }
        XCTAssertEqual(Shortcut.standard(.restore), .off)
        XCTAssertEqual(Shortcut.standard(.clipboard), .off)
    }

    @MainActor func testCaptureMenuMatchesShortcuts() throws {
        _ = NSApplication.shared
        let controller = App.shared
        let menu = NSMenu()
        controller.menuNeedsUpdate(menu)
        for action in Action.allCases {
            let item = try XCTUnwrap(menu.items.first { ($0.representedObject as? Action) == action })
            XCTAssertTrue(item.target === controller)
            XCTAssertTrue(controller.responds(to: try XCTUnwrap(item.action)))
            let shortcut = Shortcut.lookup(action)
            if shortcut != .off {
                XCTAssertEqual(item.attributedTitle?.string, action.name + "\t" + shortcut.description)
            } else {
                XCTAssertEqual(item.title, action.name)
            }
        }
    }

    func testStitch() throws {
        let base = try bitmap()
        var stitch = Stitcher()
        for y in [0, 105, 296, 300, 554, 580] {
            let next = try XCTUnwrap(base.cropping(to: CGRect(x: 0, y: y, width: 360, height: 320)))
            XCTAssertEqual(stitch.append(next), .added)
            XCTAssertEqual(stitch.append(next), .unchanged)
            XCTAssertEqual(stitch.height, 320 + y)
        }
        let image = try XCTUnwrap(stitch.result())
        XCTAssertEqual(image.size, base.size)
        XCTAssertEqual(try Media.encode(image), try Media.encode(base))
    }
    func testHorizontalStitch() throws {
        let base = try XCTUnwrap(
            Artwork.bitmap(CGSize(width: 800, height: 180)) { g in
                for column in 0..<800 {
                    g.setFillColor(NSColor(rgb: ((column * 1_567_867 + 217678) % 0xffffff)).cgColor)
                    g.fill(CGRect(x: column, y: 0, width: 1, height: 180))
                }
            })
        var stitch = Stitcher(horizontal: true)
        for x in [0, 125, 205, 378, 500] {
            let next = try XCTUnwrap(base.cropping(to: CGRect(x: x, y: 0, width: 300, height: 180)))
            XCTAssertEqual(stitch.append(next), .added)
        }
        XCTAssertEqual(stitch.outputWidth, 800)
        XCTAssertEqual(try Media.encode(XCTUnwrap(stitch.result())), try Media.encode(base))
    }
    func testRedactionRemainsOpaque() throws {
        let image = try bitmap()
        let cover = Mark(tool: .cover, a: CGPoint(x: 0, y: 0), b: CGPoint(x: 200, y: 300), color: 0, width: 3)
        let blur = Mark(tool: .blur, a: CGPoint(x: 10, y: 20), b: CGPoint(x: 140, y: 260), color: 0, width: 6)
        let art = Artwork(base: image, marks: [cover, blur])
        let rendered = try XCTUnwrap(art.rendered())
        let sample = try XCTUnwrap(NSBitmapImageRep(cgImage: rendered).colorAt(x: 55, y: 50))
        XCTAssertEqual(sample.rgb, 0)
        XCTAssertEqual(sample.alphaComponent, 1)
    }
    func testStitchRejectsUnrelatedFrames() throws {
        var stitch = Stitcher()
        XCTAssertEqual(stitch.append(try bitmap(180, 200)), .added)
        let unrelated = try XCTUnwrap(
            Artwork.bitmap(CGSize(width: 180, height: 200)) { g in
                g.setFillColor(NSColor.white.cgColor)
                g.fill(CGRect(x: 0, y: 0, width: 180, height: 200))
            })
        XCTAssertEqual(stitch.append(unrelated), .mismatch)
        XCTAssertEqual(stitch.height, 200)
    }
    func testRenderEditAndReadText() async throws {
        let base = try XCTUnwrap(
            Artwork.bitmap(CGSize(width: 920, height: 240)) { g in
                g.setFillColor(NSColor.white.cgColor)
                g.fill(CGRect(x: 0, y: 0, width: 920, height: 240))
            })
        let text = Mark(
            tool: .text, a: CGPoint(x: 50, y: 70), b: .zero, color: 0x111111, width: 14, text: "Welcome to PrismShot")
        var art = Artwork(base: base, marks: [text])
        let image = try XCTUnwrap(art.rendered())
        let words = try await Media.readText(image)
        XCTAssertTrue(words.lowercased().contains("welcome"), words)
        art.marks.append(Mark(tool: .cover, a: .zero, b: CGPoint(x: 920, y: 240), color: 0, width: 5))
        let hidden = try XCTUnwrap(art.rendered())
        let after = try await Media.readText(hidden)
        XCTAssertTrue(after.isEmpty)
        let saved = try art.project()
        let restored = try Artwork.openProject(saved)
        XCTAssertEqual(restored.marks.first?.text, text.text)
        XCTAssertEqual(restored.marks.last?.tool, .cover)
        XCTAssertEqual(try Media.encode(XCTUnwrap(restored.rendered())), try Media.encode(hidden))
    }
    func testFrameGradientStaysInsideArtworkOnLargerCanvas() throws {
        var art = Artwork(base: try bitmap(300, 140))
        art.frame.style = 0
        art.frame.shadow = false
        let canvas = try XCTUnwrap(
            Artwork.bitmap(CGSize(width: 500, height: 380)) { ctx in
                ctx.clear(CGRect(x: 0, y: 0, width: 500, height: 380))
                ctx.translateBy(x: 70, y: 90)
                art.draw(in: ctx)
            })
        let pixels = NSBitmapImageRep(cgImage: canvas)
        XCTAssertEqual(pixels.colorAt(x: 75, y: 95)?.alphaComponent, 1)
        for (x, y) in [(250, 60), (230, 270), (58, 152), (420, 160)] {
            XCTAssertEqual(pixels.colorAt(x: x, y: y)?.alphaComponent, 0, "Gradient escaped at \(x), \(y)")
        }
    }

    func testBackgroundAndImageTypes() throws {
        let image = try bitmap(300, 140)
        var art = Artwork(base: image)
        art.frame.style = 1
        art.frame.padding = 10
        art.frame.aspect = 1
        let framed = try XCTUnwrap(art.rendered())
        XCTAssertEqual(framed.size, CGSize(width: 328, height: 328))
        for ext in ["png", "heic", "jpg", "tiff"] {
            let data = try Media.encode(framed, format: ext)
            let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
            XCTAssertEqual(Media.decode(source)?.size, framed.size)
        }
    }
    @MainActor func testEditing() throws {
        let editor = EditorModel(Artwork(base: try bitmap()), title: "sample")
        editor.insert(try bitmap(200, 100))
        editor.duplicate()
        XCTAssertEqual(editor.artwork.marks.count, 2)
        editor.undo()
        XCTAssertEqual(editor.artwork.marks.count, 1)
        editor.redo()
        XCTAssertEqual(editor.artwork.marks.count, 2)
        editor.cropRect = CGRect(x: 10, y: 30, width: 100, height: 110)
        editor.crop()
        XCTAssertEqual(editor.artwork.base.size, CGSize(width: 100, height: 110))
        editor.transform("rotate")
        XCTAssertEqual(editor.artwork.base.size, CGSize(width: 110, height: 100))
    }
    @MainActor func testLocalWindowScreenCaptureKit() async throws {
        guard ProcessInfo.processInfo.environment["LIVE_TEST"] == "1" else {
            throw XCTSkip("Set LIVE_TEST=1 in a graphical login session.")
        }
        _ = NSApplication.shared
        Defaults.register()
        let win = NSWindow(
            contentRect: CGRect(x: 180, y: 170, width: 480, height: 320), styleMask: [.borderless],
            backing: .buffered, defer: false)
        win.backgroundColor = NSColor(rgb: 0x31A3E5)
        win.hasShadow = false
        win.isReleasedWhenClosed = false
        win.orderFrontRegardless()
        defer { win.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(450))
        let own = try await SCShareableContent.currentProcess
        let match = try XCTUnwrap(own.windows.first(where: { $0.windowID == win.windowNumber }))
        let source = Source(
            filter: SCContentFilter(desktopIndependentWindow: match), screen: try XCTUnwrap(win.screen), window: true)
        let frame = try await source.still()
        XCTAssertGreaterThanOrEqual(frame.width, 480)
        let center = try XCTUnwrap(
            NSBitmapImageRep(cgImage: frame).colorAt(x: frame.width / 2, y: frame.height / 2)?.usingColorSpace(.sRGB))
        XCTAssertEqual(center.blueComponent, 0.898, accuracy: 0.05)
        XCTAssertEqual(center.redComponent, 0.192, accuracy: 0.05)
        let reader = StreamFrames()
        let test = try await reader.current(source)
        reader.stop()
        XCTAssertEqual(test.width, source.config().width)
        XCTAssertEqual(test.height, source.config().height)
        try FileManager.default.createDirectory(at: Library.root, withIntermediateDirectories: true)
        let motion = Motion()
        let done = expectation(description: "Stop and finalize MP4")
        var result: Result<Clip, Error>?
        motion.onResult = {
            result = $0
            done.fulfill()
        }
        try await motion.record(source)
        for i in 0..<12 {
            win.backgroundColor = NSColor(rgb: i % 2 == 0 ? 0x915AE9 : 0x27BCD2)
            win.display()
            try await Task.sleep(for: .milliseconds(105))
        }
        motion.stop()
        await fulfillment(of: [done], timeout: 10)
        let clip = try XCTUnwrap(result).get()
        defer { try? FileManager.default.removeItem(at: clip.url) }
        let length = try await AVURLAsset(url: clip.url).load(.duration).seconds
        XCTAssertGreaterThan(length, 0.7)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let gif = temp.appendingPathComponent("demo.gif")
        let mp4 = temp.appendingPathComponent("cut.mp4")
        try await Video.gif(clip.url, to: gif, start: 0.1, end: 0.6)
        let frames = try XCTUnwrap(CGImageSourceCreateWithURL(gif as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(frames), 6)
        try await Video.trim(clip.url, to: mp4, start: 0.1, end: 0.6, mute: true)
        let trimmed = try await AVURLAsset(url: mp4).load(.duration).seconds
        XCTAssertEqual(trimmed, 0.5, accuracy: 0.1)
    }
}
