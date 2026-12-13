import AVFoundation
import CoreVideo
import Metal

/// What a pilot's headset shows while SYLVARA's MK-Ultra Shot has their mech (`MindControl.swift`): not what the mech
/// sees, but water, clip after clip (`Assets/video/feed`, made with Grok from the user's prompts), as if nothing were
/// wrong. The clips play in a shuffled order, each to its end, round and round, on the game's own clock (`step`), so
/// that a picture taken offscreen shows a frame as surely as the game does.
///
/// Decoded a frame at a time by an `AVAssetReader` into a texture the HUD draws with `UIBatch.image` (display colours).
final class HijackFeed {
    /// The clips, in the order they were found; nil until first wanted.
    private static var clips: [URL]?

    static func clipURLs() -> [URL] {
        if let c = clips { return c }
        let dir = AssetPath.root.appendingPathComponent("video/feed")
        let found = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == "mp4" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        clips = found
        return found
    }

    private let device: MTLDevice
    private var cache: CVMetalTextureCache?
    private var order: [Int] = []
    private var reader: AVAssetReader?
    private var output: AVAssetReaderTrackOutput?
    /// The clip playing (its place in `clipURLs`), how far into it the feed is, and when the next frame is due.
    private(set) var clip: Int?
    private var time: Double = 0
    private var nextFrameAt: Double = 0
    /// The frame on show, and the ones before it that a frame still on the GPU may be reading.
    private var shown: [(CVMetalTexture, MTLTexture)] = []
    /// Told of each clip as it starts, and how long its picture runs, for its sound.
    var onClip: ((URL, Double) -> Void)?

    init(device: MTLDevice) {
        self.device = device
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
    }

    /// The frame to show now.
    var texture: MTLTexture? { shown.last?.1 }

    /// The aspect of the frame on show (width over height).
    var aspect: Float {
        guard let t = texture else { return 16 / 9 }
        return Float(t.width) / Float(Swift.max(t.height, 1))
    }

    var playing: Bool { reader != nil }

    /// The feed moves on by `dt`, starting if it hadn't: a clip that ends is followed by the next.
    func step(dt: Float) {
        let urls = HijackFeed.clipURLs()
        guard !urls.isEmpty else { return }
        if reader == nil { startNext(urls) }
        time += Double(dt)
        // Up to the frame due now: a slow frame decodes past the ones it missed, and after a long stall the feed carries
        // on from where it got to rather than racing to catch up.
        var decoded = 0
        while time >= nextFrameAt {
            guard let output, let sample = output.copyNextSampleBuffer() else {
                // The clip is over: the next one, from its start.
                guard decoded < 16 else { return }
                startNext(urls)
                guard reader != nil else { return }
                decoded += 1
                continue
            }
            decoded += 1
            let pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample))
            let duration = CMTimeGetSeconds(CMSampleBufferGetDuration(sample))
            nextFrameAt = pts + (duration.isFinite && duration > 0 ? duration : 1.0 / 24)
            if time < nextFrameAt || decoded >= 8 {
                show(sample)
                if time >= nextFrameAt { time = pts }
                break
            }
        }
    }

    /// Stops; the next `step` starts a fresh clip.
    func stop() {
        reader?.cancelReading()
        reader = nil
        output = nil
        clip = nil
        shown.removeAll()
    }

    private func startNext(_ urls: [URL]) {
        reader?.cancelReading()
        reader = nil
        output = nil
        if order.isEmpty {
            order = Array(urls.indices).shuffled()
            // Never the same clip twice running across a reshuffle.
            if order.count > 1, order.first == clip { order.swapAt(0, order.count - 1) }
        }
        let i = order.removeFirst()
        let asset = AVURLAsset(url: urls[i])
        guard let track = asset.tracks(withMediaType: .video).first, let r = try? AVAssetReader(asset: asset) else { return }
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        out.alwaysCopiesSampleData = false
        guard r.canAdd(out) else { return }
        r.add(out)
        guard r.startReading() else { return }
        reader = r
        output = out
        clip = i
        time = 0
        nextFrameAt = 0
        onClip?(urls[i], CMTimeGetSeconds(track.timeRange.duration))
    }

    private func show(_ sample: CMSampleBuffer) {
        guard let cache, let image = CMSampleBufferGetImageBuffer(sample) else { return }
        let w = CVPixelBufferGetWidth(image), h = CVPixelBufferGetHeight(image)
        var cv: CVMetalTexture?
        guard CVMetalTextureCacheCreateTextureFromImage(nil, cache, image, nil, .bgra8Unorm, w, h, 0, &cv) == kCVReturnSuccess,
              let cv, let tex = CVMetalTextureGetTexture(cv) else { return }
        shown.append((cv, tex))
        if shown.count > 4 { shown.removeFirst() }
    }
}
