import AVKit
import ImageIO
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers

// Compare rows of the last accepted frame. The rows are reduced horizontally only
// so a one-pixel displacement remains detectable at Retina resolution.
struct Stitcher {
    private static let samples = 48
    let horizontal: Bool
    init(horizontal: Bool = false) { self.horizontal = horizontal }
    var outputWidth: Int { horizontal ? height : width }
    var outputHeight: Int { horizontal ? width : height }
    private func rotated(_ image: CGImage, clockwise: Bool) -> CGImage? {
        Artwork.bitmap(CGSize(width: image.height, height: image.width)) { ctx in
            if clockwise {
                ctx.translateBy(x: image.size.height, y: 0)
                ctx.rotate(by: .pi / 2)
            } else {
                ctx.translateBy(x: 0, y: image.size.width)
                ctx.rotate(by: -.pi / 2)
            }
            ctx.paint(image, CGRect(origin: .zero, size: image.size))
        }
    }
    private var previous: [UInt8] = []
    private var slices: [CGImage] = []
    private(set) var width = 0
    private(set) var height = 0
    private var frameHeight = 0
    private(set) var count = 0
    enum Change { case added, unchanged, mismatch, limit }
    mutating func append(_ input: CGImage) -> Change {
        if horizontal {
            guard let image = rotated(input, clockwise: true) else { return .limit }
            return addRows(image)
        }
        return addRows(input)
    }
    private mutating func addRows(_ image: CGImage) -> Change {
        let n = Self.samples
        let h = image.height
        guard h >= 80, image.width >= 40 else { return .mismatch }
        var rows = [UInt8](repeating: 0, count: n * h)
        let ok = rows.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let ctx = CGContext(
                    data: buffer.baseAddress, width: n, height: h, bitsPerComponent: 8, bytesPerRow: n,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: h))
            return true
        }
        guard ok else { return .mismatch }
        if previous.isEmpty {
            width = image.width
            height = h
            frameHeight = h
            count = 1
            previous = rows
            slices = [image]
            return .added
        }
        guard h == frameHeight, width == image.width else { return .mismatch }
        let inset = max(1, h / 50)
        func error(_ shift: Int, stride step: Int, stop: Double) -> Double {
            var sum = 0
            var total = 0
            let length = h - shift - inset
            for y in stride(from: inset, to: length, by: step) {
                let i = (y + shift) * n
                let j = y * n
                for x in 2..<(n - 2) {
                    sum += abs(Int(previous[i + x]) - Int(rows[j + x]))
                }
                total += n - 4
                if total > 500 && Double(sum) > stop * Double(total) * 2 { return 1e6 }
            }
            return Double(sum) / Double(max(1, total))
        }
        let still = error(0, stride: 2, stop: 255)
        if still < 0.025 { return .unchanged }
        var best = min(still * 0.68, 4.0)
        var shift = 0
        for delta in 1...Int(Double(h) * 0.82) {
            let rough = error(delta, stride: max(1, (h - delta) / 80), stop: max(0.7, best))
            if rough <= best + 0.25 {
                let precise = error(delta, stride: 1, stop: max(0.7, best))
                if precise < best {
                    shift = delta
                    best = precise
                    if best == 0 { break }
                }
            }
        }
        guard shift > 0 else { return .mismatch }
        guard (height + shift) * width <= 90_000_000, height + shift <= 60_000 else { return .limit }
        guard let slice = image.cropping(to: CGRect(x: 0, y: h - shift, width: width, height: shift)) else {
            return .mismatch
        }
        // Detach from the source's much larger backing store.
        guard
            let copied = Artwork.bitmap(
                slice.size, draw: { $0.paint(slice, CGRect(origin: .zero, size: slice.size)) })
        else { return .limit }
        slices.append(copied)
        previous = rows
        count += 1
        height += shift
        return .added
    }
    func result() -> CGImage? {
        guard
            let result = Artwork.bitmap(
                CGSize(width: width, height: height),
                draw: { ctx in
                    var y = 0
                    for slice in slices {
                        ctx.paint(slice, CGRect(x: 0, y: y, width: width, height: slice.height))
                        y += slice.height
                    }
                })
        else { return nil }
        return horizontal ? rotated(result, clockwise: false) : result
    }
}

@MainActor final class Motion: NSObject, ObservableObject, SCRecordingOutputDelegate, SCStreamDelegate {
    @Published var message = ""
    @Published var subtitle = ""
    @Published var busy = false
    var onResult: ((Result<Clip, Error>) -> Void)?
    private var timer: Timer?
    private var stream: SCStream?
    private var output: SCRecordingOutput?
    private var file: Clip?
    private var captureTask: Task<Void, Never>?
    private var stitcher = Stitcher()
    private var panel: KeyPanel?
    private var scrollFrames: StreamFrames?
    private var scrolling = false
    private var encodingGIF = false
    private var gif = false
    private var started = Date()
    private var cancelled = false
    var tick: ((String) -> Void)?
    func show(_ source: Source) {
        let screen = source.screen
        let area = source.rect ?? .zero
        let visible = screen.visibleFrame
        var y = visible.minY + 24
        if scrolling && screen.frame.height - area.maxY < 108 {
            y = visible.maxY - 84
        }
        let rect = CGRect(x: visible.midX - 189, y: y, width: 378, height: 66)
        let p = KeyPanel(rect, passive: true)
        p.level = .statusBar
        p.contentView = NSHostingView(rootView: MotionBar(motion: self, scrolling: scrolling))
        panel = p
        p.orderFrontRegardless()
    }
    func scroll(_ source: Source) {
        scrolling = true
        let reader = StreamFrames()
        scrollFrames = reader
        stitcher = Stitcher(horizontal: Defaults.on("horizontal"))
        let instruction = stitcher.horizontal ? "Scroll right slowly" : "Scroll down slowly"
        message = instruction
        subtitle = "Keep the content inside your selection"
        show(source)
        captureTask = Task {
            do {
                while !Task.isCancelled {
                    let image = try await reader.current(source)
                    try Task.checkCancellation()
                    guard image.height >= (stitcher.horizontal ? 40 : 80),
                        image.width >= (stitcher.horizontal ? 80 : 40)
                    else {
                        throw Failure("The selected area is too small to stitch. Select a larger area.")
                    }
                    let current = stitcher
                    let (next, result) = await Task.detached(priority: .userInitiated) {
                        var next = current
                        let result = next.append(image)
                        return (next, result)
                    }.value
                    try Task.checkCancellation()
                    stitcher = next
                    switch result {
                    case .added, .unchanged: message = instruction
                    case .mismatch: message = "Scroll back a little to match"
                    case .limit: message = "Size limit reached"
                    }
                    subtitle = "\(next.outputWidth) × \(next.outputHeight) px   ·   \(next.count) frames"
                    if result == .limit {
                        reader.stop()
                        break
                    }
                    try await Task.sleep(for: .milliseconds(190))
                }
            } catch {
                if !Task.isCancelled { finish(.failure(error)) }
            }
        }
    }
    func record(_ source: Source) async throws {
        gif = Defaults.string("videoType") == "GIF"
        let config = source.config(video: true)
        guard config.width >= 16, config.height >= 16 else { throw Failure("Select a larger recording area.") }
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(Defaults.int("fps")))
        config.showMouseClicks = Defaults.on("clicks")
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.capturesAudio = !gif && Defaults.on("audio")
        config.excludesCurrentProcessAudio = true
        if !gif && Defaults.on("mic") {
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                throw Failure("Enable Microphone access for PrismShot or turn off microphone recording.")
            }
            config.captureMicrophone = true
        }
        let stream = SCStream(filter: source.filter, configuration: config, delegate: self)
        self.stream = stream
        let clip = Clip("Recording", ext: "mp4")
        file = clip
        let settings = SCRecordingOutputConfiguration()
        settings.outputURL = clip.url
        settings.outputFileType = .mp4
        settings.videoCodecType = .h264
        let output = SCRecordingOutput(configuration: settings, delegate: self)
        self.output = output
        try stream.addRecordingOutput(output)
        try await stream.startCapture()
        guard onResult != nil && !busy else { return }
        started = Date()
        subtitle = "\(gif ? "GIF" : "MP4")   ·   \(config.width) × \(config.height) px"
        update()
        show(source)
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }
    }
    func update() {
        let elapsed = Int(Date().timeIntervalSince(started))
        let time = String(format: "%02d:%02d", elapsed / 60, elapsed % 60)
        message = "Recording   \(time)"
        tick?(time)
        if gif && elapsed >= 60 { stop() }
    }
    func stop(discard: Bool = false) {
        guard !busy else { return }
        busy = true
        cancelled = discard
        timer?.invalidate()
        captureTask?.cancel()
        message = "Finishing…"
        if scrolling {
            scrollFrames?.stop()
            if discard {
                finish(.failure(CancellationError()))
                return
            }
            let current = stitcher
            Task {
                do {
                    guard let image = await Task.detached(operation: { current.result() }).value else {
                        throw Failure("No frames were captured.")
                    }
                    let clip = Clip("Scroll")
                    try await Media.write(image, to: clip.url)
                    finish(.success(clip))
                } catch { finish(.failure(error)) }
            }
        } else if let stream {
            Task {
                do { try await stream.stopCapture() } catch { finish(.failure(error)) }
            }
        }
    }
    private func finish(_ result: Result<Clip, Error>) {
        guard let callback = onResult else { return }
        onResult = nil
        scrollFrames?.stop()
        scrollFrames = nil
        timer?.invalidate()
        panel?.orderOut(nil)
        panel = nil
        captureTask?.cancel()
        captureTask = nil
        output = nil
        stream = nil
        callback(result)
    }
    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in
            guard let clip = self.file, onResult != nil else { return }
            if cancelled {
                try? FileManager.default.removeItem(at: clip.url)
                finish(.failure(CancellationError()))
            } else if gif {
                timer?.invalidate()
                busy = true
                encodingGIF = true
                message = "Encoding GIF…"
                do {
                    let gifClip = Clip("Recording", ext: "gif")
                    try await Video.gif(clip.url, to: gifClip.url)
                    try? FileManager.default.removeItem(at: clip.url)
                    finish(.success(gifClip))
                } catch {
                    finish(.success(clip))
                    App.shared.alert(error)
                }
            } else {
                finish(.success(clip))
            }
        }
    }
    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        Task { @MainActor in self.finish(.failure(error)) }
    }
    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            if self.onResult != nil && !self.encodingGIF { self.finish(.failure(error)) }
        }
    }
}

struct MotionBar: View {
    @ObservedObject var motion: Motion
    let scrolling: Bool
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: scrolling ? Action.scroll.icon : "record.circle.fill").font(.title2).foregroundStyle(
                scrolling ? .cyan : .red)
            VStack(alignment: .leading, spacing: 4) {
                Text(motion.message).fontWeight(.semibold).monospacedDigit()
                Text(motion.subtitle).font(.caption).foregroundStyle(.secondary)
            }.lineLimit(1)
            Spacer()
            Button {
                motion.stop(discard: true)
            } label: {
                Image(systemName: "trash")
            }.buttonStyle(.plain).help("Discard")
            Button(scrolling ? "Done" : "Stop") { motion.stop() }.buttonStyle(.borderedProminent)
        }.padding(.horizontal, 16).frame(width: 378, height: 66).disabled(motion.busy)
            .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 18))
            .environment(\.colorScheme, .dark)
    }
}

enum Video {
    static func gif(_ url: URL, to target: URL, start: Double = 0, end: Double? = nil) async throws {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > start else { throw Failure("The recording is empty.") }
        let length = min(60, (end ?? duration) - start)
        let fps = 12.0
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 960, height: 960)
        let count = max(1, Int(ceil(length * fps)))
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.08, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = gen.requestedTimeToleranceBefore
        guard
            let dest = CGImageDestinationCreateWithURL(target as CFURL, UTType.gif.identifier as CFString, count, nil)
        else { throw Failure("Cannot create a GIF.") }
        CGImageDestinationSetProperties(
            dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let delay = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / fps]] as CFDictionary
        for i in 0..<count {
            let time = CMTime(seconds: start + Double(i) / fps, preferredTimescale: 600)
            let frame = try await gen.image(at: time).image
            autoreleasepool { CGImageDestinationAddImage(dest, frame, delay) }
        }
        guard CGImageDestinationFinalize(dest) else { throw Failure("Cannot finish encoding this GIF.") }
    }
    static func trim(_ url: URL, to target: URL, start: Double, end: Double, mute: Bool) async throws {
        let asset = AVURLAsset(url: url)
        let input: AVAsset
        if mute {
            let composition = AVMutableComposition()
            guard let track = try await asset.loadTracks(withMediaType: .video).first,
                let layer = composition.addMutableTrack(
                    withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
            else {
                throw Failure("Video track is missing.")
            }
            try layer.insertTimeRange(try await track.load(.timeRange), of: track, at: .zero)
            layer.preferredTransform = try await track.load(.preferredTransform)
            input = composition
        } else {
            input = asset
        }
        guard let session = AVAssetExportSession(asset: input, presetName: AVAssetExportPresetHighestQuality) else {
            throw Failure("Unable to export this video.")
        }
        session.timeRange = CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600), end: CMTime(seconds: end, preferredTimescale: 600)
        )
        try await session.export(to: target, as: .mp4)
    }
}

struct PlayerHost: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView(frame: CGRect(x: 0, y: 0, width: 640, height: 360))
        view.controlsStyle = .inline
        view.showsFullScreenToggleButton = true
        view.player = player
        return view
    }
    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }
    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player?.pause()
        view.player = nil
    }
}

struct VideoView: View {
    let clip: Clip
    @State private var player = AVPlayer()
    @State private var start = 0.0
    @State private var end = 0.0
    @State private var duration = 0.0
    @State private var busy = false
    @State private var mute = false
    private func scrub(_ value: Double) {
        player.pause()
        player.seek(
            to: CMTime(seconds: value, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    private func export(gif: Bool) {
        busy = true
        player.pause()
        let new = Clip(gif ? "Animation" : "Trimmed", ext: gif ? "gif" : "mp4")
        Task {
            defer { busy = false }
            do {
                if gif {
                    try await Video.gif(clip.url, to: new.url, start: start, end: end)
                } else {
                    try await Video.trim(clip.url, to: new.url, start: start, end: end, mute: mute)
                }
                try App.shared.accept(new)
            } catch { App.shared.alert(error) }
        }
    }
    var body: some View {
        VStack(spacing: 14) {
            PlayerHost(player: player).frame(maxWidth: .infinity, maxHeight: .infinity).background(.black)
            if duration > 0.05 {
                HStack {
                    Text("In").frame(width: 30)
                    Slider(value: $start, in: 0...duration).onChange(of: start) { _, v in
                        start = min(v, end - 0.05)
                        scrub(start)
                    }
                    Text(String(format: "%.2f s", start)).monospacedDigit().frame(width: 80)
                }
                HStack {
                    Text("Out").frame(width: 30)
                    Slider(value: $end, in: 0...duration).onChange(of: end) { _, v in
                        end = max(v, start + 0.05)
                        scrub(end)
                    }
                    Text(String(format: "%.2f s", end)).monospacedDigit().frame(width: 80)
                }
            }
            HStack(spacing: 14) {
                Toggle("Mute", isOn: $mute).onChange(of: mute) { _, v in player.isMuted = v }
                if busy {
                    ProgressView().controlSize(.small)
                    Text("Exporting…")
                }
                Spacer()
                Button("Save Original…") { App.shared.save(clip, ask: true) }
                Button("Make GIF") { export(gif: true) }.disabled(end - start > 60).help("Select up to 60 seconds")
                Button("Save Trimmed Copy") { export(gif: false) }.buttonStyle(.borderedProminent)
            }.disabled(busy || duration == 0)
        }.padding(18).frame(minWidth: 640, minHeight: 460)
            .task {
                let asset = AVURLAsset(url: clip.url)
                player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
                if let length = try? await asset.load(.duration).seconds, length.isFinite {
                    duration = length
                    end = length
                }
            }.onDisappear { player.pause() }
    }
}
