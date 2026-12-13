import AppKit
import ScreenCaptureKit
import XCTest

@testable import PrismShot

final class WindowRecognitionTests: XCTestCase {
    // A repeatable sample for #1. This covers a real window, crop and Vision, but not hotkey or clipboard delivery.
    @MainActor func testReadTextFromCroppedWindow() async throws {
        guard ProcessInfo.processInfo.environment["LIVE_TEST"] == "1" else {
            throw XCTSkip("Set LIVE_TEST=1 in a graphical login session.")
        }
        _ = NSApplication.shared
        let rect = CGRect(x: 120, y: 160, width: 480, height: 260)
        let panel = KeyPanel(rect, passive: true)
        panel.backgroundColor = .white
        panel.hasShadow = false
        for (i, sample) in ["Capture an area", "Outside the selection"].enumerated() {
            let label = NSTextField(labelWithString: sample)
            label.textColor = .black
            label.font = .systemFont(ofSize: 24)
            label.frame = CGRect(x: 25, y: 180 - 140 * i, width: 410, height: 40)
            panel.contentView?.addSubview(label)
        }
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(400))
        let windows = try await SCShareableContent.currentProcess.windows
        let own = try XCTUnwrap(windows.first { $0.windowID == panel.windowNumber })
        let source = Source(
            filter: SCContentFilter(desktopIndependentWindow: own), screen: try XCTUnwrap(panel.screen), window: true)
        let frame = try await SCScreenshotManager.captureImage(
            contentFilter: source.filter, configuration: source.config())
        let selector = SelectionView(frame: CGRect(origin: .zero, size: rect.size))
        selector.source = source
        selector.action = .text
        selector.frozen = frame
        var selected: CGImage?
        selector.finish = { selected = $0?.1 }
        selector.submit(CGRect(x: 8, y: 12, width: 380, height: 96))
        let result = try await Media.readText(XCTUnwrap(selected)).lowercased()
        XCTAssertTrue(result.contains("capture an area"), result)
        XCTAssertFalse(result.contains("outside"), result)
    }
}
