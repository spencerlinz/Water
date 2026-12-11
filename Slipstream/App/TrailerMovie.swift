import AVFoundation
import CoreVideo
import Foundation
import Metal

/// The trailer's video: rendered frames straight into an H.264 encoder, no pictures written in between. Then, with
/// the mixed sound, into the finished file.
final class TrailerMovie {
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let fps: Int32
    private(set) var frames = 0
    /// Done to the next frame's picture before it goes in.
    var patch: ((CVPixelBuffer) -> Void)?

    init?(url: URL, width: Int, height: Int, fps: Int) {
        try? FileManager.default.removeItem(at: url)
        guard let w = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return nil }
        writer = w
        self.fps = Int32(fps)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: fps > 30 ? 30_000_000 : 20_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: fps,
                AVVideoAllowFrameReorderingKey: true,
                AVVideoExpectedSourceFrameRateKey: fps,
            ],
        ]
        input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        guard writer.canAdd(input) else { return nil }
        writer.add(input)
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)
    }

    /// The renderer's last frame, as frame number `n`.
    func append(_ renderer: Renderer, frame n: Int) {
        guard let tex = renderer.final, let pool = adaptor.pixelBufferPool else { return }
        var pb: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
        guard let buffer = pb else { return }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let base = CVPixelBufferGetBaseAddress(buffer) {
            tex.getBytes(base, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), from: MTLRegionMake2D(0, 0, tex.width, tex.height), mipmapLevel: 0)
        }
        patch?(buffer)
        CVPixelBufferUnlockBaseAddress(buffer, [])
        CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.001) }
        if !adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: fps)) {
            print("trailer: frame \(n) not written: \(writer.error?.localizedDescription ?? "?")")
        }
        frames += 1
    }

    func finish() {
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        if writer.status != .completed { print("trailer: video not finished: \(writer.error?.localizedDescription ?? "?")") }
    }

    /// The video as it is, with the sound (any file AVFoundation reads) encoded as AAC, into an MP4.
    static func mux(video: URL, audio: URL, to out: URL) -> Bool {
        try? FileManager.default.removeItem(at: out)
        let vAsset = AVURLAsset(url: video), aAsset = AVURLAsset(url: audio)
        guard let vTrack = vAsset.tracks(withMediaType: .video).first, let aTrack = aAsset.tracks(withMediaType: .audio).first,
              let vReader = try? AVAssetReader(asset: vAsset), let aReader = try? AVAssetReader(asset: aAsset),
              let writer = try? AVAssetWriter(outputURL: out, fileType: .mp4) else { return false }
        let vOut = AVAssetReaderTrackOutput(track: vTrack, outputSettings: nil)
        let aOut = AVAssetReaderTrackOutput(track: aTrack, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
        ])
        vReader.add(vOut)
        aReader.add(aOut)
        let formatHint = vTrack.formatDescriptions.first.map { $0 as! CMFormatDescription }
        let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: formatHint)
        let aIn = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 256_000,
        ])
        vIn.expectsMediaDataInRealTime = false
        aIn.expectsMediaDataInRealTime = false
        writer.add(vIn)
        writer.add(aIn)
        guard vReader.startReading(), aReader.startReading(), writer.startWriting() else { return false }
        writer.startSession(atSourceTime: .zero)
        let group = DispatchGroup()
        for (input, output, label) in [(vIn, vOut, "video"), (aIn, aOut, "audio")] {
            group.enter()
            let q = DispatchQueue(label: "trailer-mux-\(label)")
            input.requestMediaDataWhenReady(on: q) {
                while input.isReadyForMoreMediaData {
                    guard let sb = output.copyNextSampleBuffer() else {
                        input.markAsFinished()
                        group.leave()
                        return
                    }
                    input.append(sb)
                }
            }
        }
        group.wait()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        if writer.status != .completed { print("trailer: mux failed: \(writer.error?.localizedDescription ?? "?")") }
        return writer.status == .completed
    }
}

/// A film made before, read back a frame at a time.
final class MovieFrames {
    private let reader: AVAssetReader
    private let output: AVAssetReaderTrackOutput
    private var last: CVPixelBuffer?

    init?(url: URL) {
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first, let r = try? AVAssetReader(asset: asset) else { return nil }
        reader = r
        output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(output)
        guard reader.startReading() else { return nil }
    }

    /// The next frame, or the last one over again when there are no more.
    func next() -> CVPixelBuffer? {
        if let s = output.copyNextSampleBuffer(), let b = CMSampleBufferGetImageBuffer(s) { last = b }
        return last
    }

    /// Lays `a` over `b` from the left to `edge` of the way across, with a bright line where it ends.
    static func lay(_ a: CVPixelBuffer, over b: CVPixelBuffer, to edge: Float) {
        CVPixelBufferLockBaseAddress(a, .readOnly)
        CVPixelBufferLockBaseAddress(b, [])
        defer {
            CVPixelBufferUnlockBaseAddress(b, [])
            CVPixelBufferUnlockBaseAddress(a, .readOnly)
        }
        guard let pa = CVPixelBufferGetBaseAddress(a), let pb = CVPixelBufferGetBaseAddress(b) else { return }
        let w = Swift.min(CVPixelBufferGetWidth(a), CVPixelBufferGetWidth(b)), h = Swift.min(CVPixelBufferGetHeight(a), CVPixelBufferGetHeight(b))
        let ra = CVPixelBufferGetBytesPerRow(a), rb = CVPixelBufferGetBytesPerRow(b)
        let x = Swift.min(Swift.max(Int(edge * Float(w)), 0), w)
        // (Between the bars above and below.)
        let bar = Int(Float(h) * TrailerTitles.barHeight / Trailer.ui.y)
        for y in bar..<(h - bar) {
            memcpy(pb + y * rb, pa + y * ra, x * 4)
            guard x > 0, x < w else { continue }
            let row = (pb + y * rb).assumingMemoryBound(to: UInt8.self)
            for k in Swift.max(0, x - 3)..<Swift.min(w, x + 3) {
                row[k * 4] = 235
                row[k * 4 + 1] = 245
                row[k * 4 + 2] = 255
            }
        }
    }
}
