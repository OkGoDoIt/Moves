import AVFoundation
import SwiftUI
import UIKit

/// Draws the story's frames as pictures for sharing.
@MainActor
enum YearReviewRenderer {
    /// Renders every frame of the style at 1080 × 1920 with `ImageRenderer` (scale 1).
    /// The country outlines and the photos are loaded first; the photos are let go when
    /// the last frame is drawn.
    static func images(stats: YearReviewStats, style: YearReviewStyle) async -> [UIImage] {
        let context = await context(for: stats)
        return await images(frames: YearReviewFrame.frames(for: style), context: context)
    }

    /// Everything a frame needs, loaded.
    static func context(for stats: YearReviewStats, units: YearReviewUnits = .current) async -> YearReviewStoryContext {
        YearReviewFonts.registerIfNeeded()
        let world = await YearReviewWorld.load()
        let photos = await YearReviewAssets.loadPhotos(for: stats)
        return YearReviewStoryContext(stats: stats, units: units, world: world, photos: photos)
    }

    /// One frame at a time: each is a 1080 × 1920 bitmap (about 8 MB), and drawing them
    /// together would hold every frame's layers at once.
    static func images(frames: [YearReviewFrame], context: YearReviewStoryContext) async -> [UIImage] {
        var images: [UIImage] = []
        for frame in frames {
            if let image = image(of: frame, context: context) {
                images.append(image)
            }
            // Let the screen draw between frames.
            await Task.yield()
        }
        return images
    }

    static func image(of frame: YearReviewFrame, context: YearReviewStoryContext) -> UIImage? {
        YearReviewFonts.registerIfNeeded()
        let renderer = ImageRenderer(content: YearReviewFrameView(frame: frame, context: context))
        renderer.scale = 1
        renderer.isOpaque = true
        renderer.proposedSize = ProposedViewSize(YearReviewCanvasSize.size)
        guard let drawn = renderer.uiImage else { return nil }
        // Flatten to plain bitmap data, so the share sheet holds a picture and not the
        // renderer's view tree (and the photos it references).
        guard let data = drawn.jpegData(compressionQuality: 0.94), let flat = UIImage(data: data) else { return drawn }
        return flat
    }
}

/// The story as a 1080 × 1920 video: each frame held with a slow push-in, the next one
/// laid on top of it like a page pasted into the scrapbook. Made from the same stills the
/// share sheet gets, so the video and the pictures always say the same thing.
enum YearReviewVideoRenderer {
    enum Failure: Error {
        case noFrames
        case writer(String)
    }

    static let framesPerSecond: Int32 = 30
    /// How long a frame sits still before the next arrives.
    static let hold: Double = 4.2
    /// How long the next frame takes to land.
    static let transition: Double = 0.7
    /// The last frame stays a little longer, so the end does not feel cut off.
    static let finalHold: Double = 5.0

    static func duration(frameCount: Int) -> Double {
        guard frameCount > 0 else { return 0 }
        return Double(frameCount - 1) * (hold + transition) + finalHold
    }

    /// Writes the video to a new file in the temporary folder and returns it. The caller
    /// removes it when the share sheet is done with it.
    /// `progress` hears how far the writing has got, 0 to 1, a few times a second.
    static func makeVideo(
        from images: [UIImage],
        name: String,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> URL {
        let frames = images.compactMap(\.cgImage)
        guard !frames.isEmpty else { throw Failure.noFrames }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("YearReviewVideo", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name).appendingPathExtension("mp4")
        try? FileManager.default.removeItem(at: url)
        try await Task.detached(priority: .userInitiated) {
            try await write(frames, to: url, progress: progress)
        }.value
        return url
    }

    private static func write(_ frames: [CGImage], to url: URL, progress: @Sendable (Double) -> Void) async throws {
        let width = Int(YearReviewCanvasSize.width)
        let height = Int(YearReviewCanvasSize.height)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 8_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoExpectedSourceFrameRateKey: framesPerSecond,
            ],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        guard writer.canAdd(input) else { throw Failure.writer("input") }
        writer.add(input)
        guard writer.startWriting() else { throw Failure.writer(writer.error?.localizedDescription ?? "start") }
        writer.startSession(atSourceTime: .zero)

        let total = Int((duration(frameCount: frames.count) * Double(framesPerSecond)).rounded(.up))
        for index in 0..<total {
            try Task.checkCancellation()
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(4))
            }
            guard let pool = adaptor.pixelBufferPool else { throw Failure.writer("pool") }
            var made: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
            guard let buffer = made else { throw Failure.writer("buffer") }
            let time = Double(index) / Double(framesPerSecond)
            draw(frames, at: time, into: buffer, width: width, height: height)
            let stamp = CMTime(value: CMTimeValue(index), timescale: framesPerSecond)
            guard adaptor.append(buffer, withPresentationTime: stamp) else {
                throw Failure.writer(writer.error?.localizedDescription ?? "append")
            }
            if index % 10 == 0 {
                progress(Double(index) / Double(total))
            }
        }
        progress(1)
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed {
            throw Failure.writer(writer.error?.localizedDescription ?? "finish")
        }
    }

    /// One moment of the video.
    private static func draw(_ frames: [CGImage], at time: Double, into buffer: CVPixelBuffer, width: Int, height: Int) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return }
        context.interpolationQuality = .high
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(UIColor.black.cgColor)
        context.fill(bounds)

        let step = hold + transition
        let index = min(Int(time / step), frames.count - 1)
        let local = time - Double(index) * step
        // Under: the frame on show, still pushing in.
        drawFrame(frames[index], in: context, bounds: bounds, zoom: zoom(of: index, at: time), offset: 0, turn: 0, shade: 0)

        // Over: the next frame being laid down, from below, turning straight as it lands.
        if index + 1 < frames.count, local > hold {
            let progress = easeOut(min((local - hold) / transition, 1))
            context.saveGState()
            context.setFillColor(UIColor.black.withAlphaComponent(0.35 * progress).cgColor)
            context.fill(bounds)
            context.restoreGState()
            drawFrame(
                frames[index + 1], in: context, bounds: bounds,
                zoom: zoom(of: index + 1, at: time),
                offset: -CGFloat(1 - progress) * bounds.height * 1.02,
                turn: CGFloat(1 - progress) * -5 * .pi / 180,
                shade: 1 - progress
            )
        }
    }

    /// A slow push-in over the whole time a frame is on screen.
    private static func zoom(of index: Int, at time: Double) -> CGFloat {
        let step = hold + transition
        let arrives = max(Double(index) * step - transition, 0)
        let span = hold + 2 * transition
        let progress = min(max((time - arrives) / span, 0), 1)
        // Small enough that nothing near an edge is cut off by the end.
        return 1 + 0.02 * CGFloat(progress)
    }

    private static func drawFrame(
        _ image: CGImage, in context: CGContext, bounds: CGRect,
        zoom: CGFloat, offset: CGFloat, turn: CGFloat, shade: CGFloat
    ) {
        context.saveGState()
        // Core Graphics counts y up from the bottom: a negative offset is below the screen.
        context.translateBy(x: bounds.midX, y: bounds.midY + offset)
        context.rotate(by: turn)
        // Push in a touch above the middle, toward the titles.
        let focus = bounds.height * 0.08
        context.translateBy(x: 0, y: focus)
        context.scaleBy(x: zoom, y: zoom)
        context.translateBy(x: -bounds.midX, y: -bounds.midY - focus)
        if shade > 0 {
            context.setShadow(offset: CGSize(width: 0, height: 18), blur: 40, color: UIColor.black.withAlphaComponent(0.5).cgColor)
        }
        context.draw(image, in: bounds)
        context.restoreGState()
    }

    private static func easeOut(_ value: Double) -> Double {
        1 - pow(1 - value, 3)
    }
}
