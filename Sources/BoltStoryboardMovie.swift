import AVFoundation
import CoreVideo
import UIKit

@MainActor
enum BoltStoryboardMovie {
    enum Failure: LocalizedError {
        case preparation, stalled, frame, output
        var errorDescription: String? {
            switch self {
            case .preparation: "Could not start MP4 export."
            case .stalled: "The video encoder did not respond."
            case .frame: "Could not render a storyboard frame."
            case .output: "The exported clip was incomplete."
            }
        }
    }

    static func write(_ plan: BoltMoviePlan, to destination: URL,
                      image: (Int) -> CGImage?, progress: (Double) -> Void) async throws {
        guard !FileManager.default.fileExists(atPath: destination.path) else { throw Failure.preparation }
        let width = plan.width, height = plan.height
        let writer = try AVAssetWriter(url: destination, fileType: .mp4)
        var success = false
        defer {
            if !success {
                if writer.status == .writing { writer.cancelWriting() }
                try? FileManager.default.removeItem(at: destination)
            }
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 3_000_000]
        ])
        let pixel = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        guard writer.canAdd(input) else { throw Failure.preparation }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? Failure.preparation }
        writer.startSession(atSourceTime: .zero)
        guard let pool = pixel.pixelBufferPool else { throw Failure.preparation }
        let deadline = ContinuousClock.now.advanced(by: .seconds(90))
        var previousShot = -1
        var still: CGImage?
        for n in 0..<plan.totalFrames {
            try Task.checkCancellation()
            if ContinuousClock.now >= deadline { throw Failure.stalled }
            guard let frame = plan.frame(n) else { throw Failure.frame }
            if previousShot != frame.shot {
                still = image(frame.shot)
                previousShot = frame.shot
            }
            guard let still else { throw Failure.frame }
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else { throw writer.error ?? Failure.output }
                if ContinuousClock.now >= deadline { throw Failure.stalled }
                try await Task.sleep(for: .milliseconds(12))
            }
            let appended = autoreleasepool {
                guard let buffer = draw(still, pool: pool, zoom: frame.zoom, width: width, height: height) else { return false }
                return pixel.append(buffer, withPresentationTime: CMTime(value: Int64(n), timescale: plan.fps))
            }
            guard appended else { throw writer.error ?? Failure.frame }
            if n % 12 == 0 {
                progress(Double(n) / Double(plan.totalFrames))
                await Task.yield()
            }
        }
        writer.endSession(atSourceTime: CMTime(value: Int64(plan.totalFrames), timescale: plan.fps))
        input.markAsFinished()
        await writer.finishWriting()
        try Task.checkCancellation()
        guard writer.status == .completed,
              let size = try destination.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              (1024..<80_000_000).contains(size) else { throw writer.error ?? Failure.output }
        try await verify(destination, seconds: Double(plan.totalFrames) / Double(plan.fps), width: width, height: height)
        try Task.checkCancellation()
        success = true
        progress(1)
    }

    nonisolated private static func verify(_ destination: URL, seconds: Double, width: Int, height: Int) async throws {
        let asset = AVURLAsset(url: destination)
        let duration = try await asset.load(.duration).seconds
        guard abs(duration - seconds) <= 0.09,
              let track = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.output }
        let dimensions = try await track.load(.naturalSize)
        guard dimensions.width == CGFloat(width), dimensions.height == CGFloat(height) else { throw Failure.output }
        let decoder = AVAssetImageGenerator(asset: asset)
        decoder.requestedTimeToleranceBefore = .zero
        decoder.requestedTimeToleranceAfter = .zero
        let picture = try await decoder.image(at: CMTime(value: 1, timescale: 4)).image
        guard picture.width == width, picture.height == height else { throw Failure.output }
    }

    private static func draw(_ image: CGImage, pool: CVPixelBufferPool, zoom: Double, width: Int, height: Int) -> CVPixelBuffer? {
        var frame: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &frame) == kCVReturnSuccess,
              let frame, CVPixelBufferLockBaseAddress(frame, []) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(frame, []) }
        let flags = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        guard let canvas = CGContext(data: CVPixelBufferGetBaseAddress(frame), width: width, height: height,
                                     bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(frame),
                                     space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: flags) else { return nil }
        let w = CGFloat(width), h = CGFloat(height)
        let iw = CGFloat(image.width), ih = CGFloat(image.height)
        let scale = max(w / iw, h / ih) * CGFloat(zoom)
        let dw = iw * scale, dh = ih * scale
        canvas.interpolationQuality = .medium
        canvas.draw(image, in: CGRect(x: (w - dw) / 2, y: (h - dh) / 2, width: dw, height: dh))
        return frame
    }
}
