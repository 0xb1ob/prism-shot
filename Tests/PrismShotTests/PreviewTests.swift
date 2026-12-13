import AppKit
import ScreenCaptureKit
import XCTest

@testable import PrismShot

final class PreviewTests: XCTestCase {
    func testTallAndPanoramicPreviews() {
        for aspect: CGFloat in [0.002, 0.8, 1, 16.0 / 9, 50] {
            for width: CGFloat in [210, 260, 420] {
                let size = PreviewStackLayout.size(aspect: aspect, maxWidth: width)
                XCTAssertLessThanOrEqual(size.height, 144)
                XCTAssertLessThanOrEqual(size.width, width)
                XCTAssertGreaterThanOrEqual(size.width, 182)
                XCTAssertGreaterThanOrEqual(size.height, 88)
            }
        }
    }

    func testPagedStackKeepsEveryCaptureAndStaysOnScreen() {
        let aspects = (0..<31).map { CGFloat(($0 % 8) + 1) / 3 }
        for corner in ["Top left", "Bottom left", "Top right", "Bottom right"] {
            for height: CGFloat in [640, 900, 1329] {
                let bounds = CGRect(x: -1280, y: 105, width: 1280, height: height)
                func page(_ n: Int) -> PreviewStackLayout {
                    PreviewStackLayout(aspects: aspects, in: bounds, maxWidth: 260, corner: corner, page: n)
                }
                var seen = [Int]()
                XCTAssertGreaterThan(page(0).pageCount, 1)
                for i in 0..<page(0).pageCount {
                    let stack = page(i)
                    seen.append(contentsOf: stack.frames.keys.sorted())
                    XCTAssertNotNil(stack.pager)
                    var frames = Array(stack.frames.values)
                    if let pager = stack.pager { frames.append(pager) }
                    for (index, frame) in frames.enumerated() {
                        XCTAssertTrue(bounds.contains(frame))
                        XCTAssertFalse(frames.prefix(index).contains { $0.intersects(frame) })
                    }
                }
                XCTAssertEqual(seen, Array(aspects.indices))
                XCTAssertEqual(page(100).page, page(0).pageCount - 1)
            }
        }
    }

    func testShortStackAnchorsAtBottomLeft() throws {
        let layout = PreviewStackLayout(
            aspects: [0.3, 2], in: CGRect(x: -100, y: 75, width: 1280, height: 720),
            maxWidth: 260, corner: "Bottom left", page: 0)
        let newest = try XCTUnwrap(layout.frames[0])
        let older = try XCTUnwrap(layout.frames[1])
        XCTAssertEqual(newest.minX, -82)
        XCTAssertEqual(newest.minY, 93)
        XCTAssertEqual(older.minY, newest.maxY + PreviewStackLayout.gap)
        XCTAssertNil(layout.pager)
    }

    @MainActor func testAutomaticCopyReplacesPreviousImage() throws {
        Defaults.register()
        XCTAssertTrue(Defaults.on("autoCopy"))
        XCTAssertEqual(Defaults.int("retention"), 0)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: file) }
        board.clearContents()
        board.setString("Old clipboard", forType: .string)
        for width in [200, 450] {
            let data = try sample(width: width, height: 310)
            try data.write(to: file, options: .atomic)
            try Media.copyScreenshot(file, to: board)
            XCTAssertEqual(board.pasteboardItems?.count, 1)
            XCTAssertNil(board.string(forType: .string))
            XCTAssertEqual(board.data(forType: .png), data)
            XCTAssertEqual(NSImage(pasteboard: board)?.pixels?.width, width)
        }
    }

    private func sample(width: Int, height: Int) throws -> Data {
        let image = try XCTUnwrap(
            Artwork.bitmap(CGSize(width: width, height: height)) { ctx in
                ctx.setFillColor(NSColor(rgb: 0x394BC1).cgColor)
                ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
                ctx.setFillColor(NSColor(rgb: 0x8FD3FF).cgColor)
                ctx.fillEllipse(in: CGRect(x: width / 3, y: height / 5, width: 212, height: 212))
            })
        return try Media.encode(image)
    }

    @MainActor func testLivePreviewLifecycle() async throws {
        guard ProcessInfo.processInfo.environment["LIVE_TEST"] == "1" else {
            throw XCTSkip("Set LIVE_TEST=1 in a graphical login session.")
        }
        _ = NSApplication.shared
        Defaults.register()
        let manager = Overlays()
        let screen = try XCTUnwrap(NSScreen.main)
        let first = Clip("Test tall")
        let next = Clip("Test wide")
        try FileManager.default.createDirectory(at: Library.root, withIntermediateDirectories: true)
        defer {
            manager.dismissAll()
            try? FileManager.default.removeItem(at: first.url)
            try? FileManager.default.removeItem(at: next.url)
        }
        try sample(width: 500, height: 1700).write(to: first.url)
        try sample(width: 720, height: 400).write(to: next.url)
        @MainActor func visible() -> [PreviewPanel] {
            NSApp.windows.compactMap { $0 as? PreviewPanel }.filter(\.isVisible).sorted {
                $0.frame.minY < $1.frame.minY
            }
        }
        manager.show(first, screen: screen)
        try await Task.sleep(for: .milliseconds(410))
        let initial = try XCTUnwrap(visible().first)
        let origin = initial.frame.origin
        XCTAssertEqual(initial.frame.height, 144)
        XCTAssertFalse(initial.canBecomeKey)
        manager.hideForCapture()
        XCTAssertTrue(visible().isEmpty)
        manager.show(next, screen: screen)
        manager.restoreAfterCapture()
        try await Task.sleep(for: .milliseconds(440))
        let pair = visible()
        XCTAssertEqual(pair.count, 2)
        let newest = try XCTUnwrap(pair.first)
        XCTAssertEqual(newest.frame.minY, origin.y, accuracy: 1)
        XCTAssertEqual(newest.alphaValue, 1, accuracy: 0.01)
        XCTAssertGreaterThan(initial.frame.minY, newest.frame.maxY)
        manager.hover(next.id, true)
        defer { manager.hover(next.id, false) }
        XCTAssertTrue(manager.handlesCloseShortcut)
        manager.hover(next.id, false)
        XCTAssertFalse(manager.handlesCloseShortcut)
        XCTAssertFalse(manager.dismissHovered(at: origin))
        manager.hover(next.id, true)
        try await Task.sleep(for: .milliseconds(250))
        if let output = ProcessInfo.processInfo.environment["PREVIEW_ARTIFACTS"] {
            let windows = try await SCShareableContent.currentProcess.windows
            for (i, panel) in pair.enumerated() {
                let match = try XCTUnwrap(windows.first { $0.windowID == panel.windowNumber })
                let source = Source(
                    filter: SCContentFilter(desktopIndependentWindow: match), screen: screen, window: true)
                let image = try await SCScreenshotManager.captureImage(
                    contentFilter: source.filter, configuration: source.config())
                try Media.encode(image).write(
                    to: URL(fileURLWithPath: output).appendingPathComponent("preview-\(i).png"))
            }
        }
        XCTAssertTrue(manager.dismissHovered(at: CGPoint(x: newest.frame.midX, y: newest.frame.midY)))
        XCTAssertFalse(manager.handlesCloseShortcut)
        try await Task.sleep(for: .milliseconds(410))
        XCTAssertEqual(visible().count, 1)
        XCTAssertEqual(initial.frame.origin, origin)
        manager.dismissAll()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(visible().isEmpty)
        XCTAssertFalse(manager.hasPreviews)
    }
}
