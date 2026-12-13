import AVFoundation
import SwiftUI
import UniformTypeIdentifiers
import Vision

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ reason: String) { errorDescription = reason }
}

enum Defaults {
    static let prefs = UserDefaults.standard
    static func register() {
        prefs.register(defaults: [
            "folder": FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/PrismShot")
                .path,
            "format": "png", "quality": 0.92, "retention": 0, "position": "Bottom left",
            "autoCopy": true,
            "size": 260.0, "showOverlay": true, "magnifier": true, "shadow": true,
            "fps": 30, "videoCursor": true, "clicks": true, "moving": "Area", "videoType": "MP4",
            "after": "Quick Access", "resolution": "Retina", "crosshair": true,
        ])
    }
    static func on(_ name: String) -> Bool { prefs.bool(forKey: name) }
    static func string(_ name: String) -> String { prefs.string(forKey: name) ?? "" }
    static func int(_ name: String) -> Int { prefs.integer(forKey: name) }
    static var folder: URL { URL(fileURLWithPath: string("folder"), isDirectory: true) }
}

enum Media {
    // The library already holds a lossless PNG. Keep it encoded, especially for long scrolling captures.
    @MainActor static func copyScreenshot(_ url: URL, to pasteboard: NSPasteboard = .general) throws {
        let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
        pasteboard.clearContents()
        guard pasteboard.setData(bytes, forType: .png) else { throw Failure("Unable to copy the screenshot.") }
    }

    static func encode(_ image: CGImage, format: String = "png", quality: Double = 0.92) throws -> Data {
        guard let uti = UTType(filenameExtension: format) else { throw Failure("Unknown image format.") }
        let data = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(data, uti.identifier as CFString, 1, nil) else {
            throw Failure("This image format is unavailable.")
        }
        CGImageDestinationAddImage(
            writer, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(writer) else {
            throw Failure("Couldn’t encode this image as \(format.uppercased()).")
        }
        return data as Data
    }
    static func decode(_ url: URL, maxSize: Int? = nil) -> CGImage? {
        guard let reader = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return decode(reader, maxSize: maxSize)
    }
    static func decode(_ reader: CGImageSource, maxSize: Int? = nil) -> CGImage? {
        guard let props = CGImageSourceCopyPropertiesAtIndex(reader, 0, nil) as? [String: Any],
            let w = props[kCGImagePropertyPixelWidth as String] as? Int,
            let h = props[kCGImagePropertyPixelHeight as String] as? Int, w > 0, h > 0,
            maxSize != nil || Double(w) * Double(h) <= 120_000_000
        else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(
            reader, 0,
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxSize ?? max(w, h),
            ] as CFDictionary)
    }
    static func thumbnail(_ url: URL) async throws -> CGImage {
        if ["mp4", "mov"].contains(url.pathExtension.lowercased()) {
            let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 720, height: 720)
            return try await gen.image(at: .zero).image
        }
        guard let image = decode(url, maxSize: 720) else { throw Failure("Missing image.") }
        return image
    }
    static func readText(_ image: CGImage) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let words = VNRecognizeTextRequest()
            words.recognitionLevel = .accurate
            words.automaticallyDetectsLanguage = true
            let codes = VNDetectBarcodesRequest()
            try VNImageRequestHandler(cgImage: image).perform([words, codes])
            let lines = words.results?.compactMap { $0.topCandidates(1).first?.string } ?? []
            let links = codes.results?.compactMap(\.payloadStringValue) ?? []
            return (links + lines).joined(separator: "\n")
        }.value
    }
    static func unique(_ folder: URL, name: String, ext: String) -> URL {
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").prefix(135)
        var count = 1
        while true {
            let suffix = count == 1 ? "" : " \(count)"
            let url = folder.appendingPathComponent("\(safe)\(suffix).\(ext)")
            if !FileManager.default.fileExists(atPath: url.path) { return url }
            count += 1
        }
    }
    static func write(_ image: CGImage, to url: URL) async throws {
        let quality = Defaults.prefs.double(forKey: "quality")
        try await Task.detached(priority: .userInitiated) {
            try encode(image, format: url.pathExtension, quality: quality).write(to: url, options: .atomic)
        }.value
    }
}

extension CGImage {
    var size: CGSize { CGSize(width: width, height: height) }
    var nsImage: NSImage { NSImage(cgImage: self, size: size) }
}
extension NSImage {
    var pixels: CGImage? { cgImage(forProposedRect: nil, context: nil, hints: nil) }
}

struct Clip: Codable, Identifiable, Hashable {
    let id: UUID
    var title: String
    let kind: String
    let created: Date
    let ext: String
    var favorite = false
    var text = ""
    var url: URL { Library.root.appendingPathComponent(id.uuidString).appendingPathExtension(ext) }
    var isVideo: Bool { ["mov", "mp4"].contains(ext) }
    var isGIF: Bool { ext == "gif" }
    var moving: Bool { isVideo || isGIF }
    static func name(_ kind: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "\(kind) \(formatter.string(from: Date()))"
    }
    init(_ kind: String, ext: String = "png") {
        title = Self.name(kind)
        id = UUID()
        created = Date()
        self.kind = kind
        self.ext = ext
    }
}

@MainActor final class Library: ObservableObject {
    nonisolated static let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PrismShot/Captures", isDirectory: true)
    @Published private(set) var clips = [Clip]()
    private var index: URL { Self.root.appendingPathComponent("library.json") }
    private var writable = true
    func load() throws {
        try FileManager.default.createDirectory(
            at: Self.root, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        if FileManager.default.fileExists(atPath: index.path) {
            do {
                clips = try JSONDecoder().decode([Clip].self, from: Data(contentsOf: index))
                    .filter { FileManager.default.fileExists(atPath: $0.url.path) }
            } catch {
                writable = false
                throw Failure("The capture index could not be read. Files are preserved in \(Self.root.path).")
            }
        }
        try prune()
    }
    func prune() throws {
        let days = Defaults.int("retention")
        guard days > 0 else { return }
        let old = clips.filter { !$0.favorite && $0.created.timeIntervalSinceNow < -Double(days) * 86400 }
        for clip in old {
            if (try? FileManager.default.removeItem(at: clip.url)) != nil {
                clips.removeAll { $0.id == clip.id }
            }
        }
        if !old.isEmpty { try persist() }
    }
    private func persist() throws {
        guard writable else { throw Failure("Library is read-only. Check \(Self.root.path).") }
        try JSONEncoder().encode(clips).write(to: index, options: .atomic)
    }
    func insert(_ clip: Clip) throws {
        clips.insert(clip, at: 0)
        try persist()
    }
    func change(_ clip: Clip) throws {
        guard let i = clips.firstIndex(where: { $0.id == clip.id }) else { return }
        clips[i] = clip
        try persist()
    }
    func trash(_ clip: Clip) throws {
        if FileManager.default.fileExists(atPath: clip.url.path) {
            try FileManager.default.trashItem(at: clip.url, resultingItemURL: nil)
        }
        clips.removeAll { $0.id == clip.id }
        try persist()
    }
}

struct Thumbnail: View {
    let clip: Clip
    @State private var image: CGImage?
    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
            } else {
                ProgressView().controlSize(.small)
            }
            if clip.moving {
                Image(systemName: "play.fill").padding(9).background(.black.opacity(0.6), in: Circle())
                    .foregroundStyle(.white)
            }
        }.task(id: clip.id) { image = try? await Media.thumbnail(clip.url) }
    }
}
