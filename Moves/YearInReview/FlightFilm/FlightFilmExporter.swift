import AVFoundation
import CoreVideo
import Foundation

/// What a video is made from. A value, so the preview and an export never share anything
/// that changes.
struct FlightFilmScene: Sendable {
    var plan: FlightFilmPlan
    var units: YearReviewUnits
    var outlines: [String: [[FlightFilmVector]]]
}

/// Writes a flight video to a file.
enum FlightFilmExporter {
    /// Makes the video on a queue of its own and returns the file, in the temporary folder.
    /// The caller removes it. `progress` hears 0 to 1 a few times a second. Stops soon after
    /// the task is cancelled.
    static func makeVideo(
        of scene: FlightFilmScene, name: String, progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("FlightVideo", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name).appendingPathExtension("mp4")
        try? FileManager.default.removeItem(at: url)
        let stop = StopFlag()
        do {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    // Blocks for the length of the export, so not one of Swift's own threads.
                    DispatchQueue(label: "FlightFilm.export", qos: .userInitiated).async {
                        continuation.resume(with: Result { try write(scene, to: url, stop: stop, progress: progress) })
                    }
                }
            } onCancel: {
                stop.set()
            }
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        return url
    }

    private final class StopFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var isSet = false

        func set() {
            lock.lock()
            isSet = true
            lock.unlock()
        }

        func check() throws {
            lock.lock()
            defer { lock.unlock() }
            if isSet { throw CancellationError() }
        }
    }

    /// Globe and lines compress badly (stars, thin bright arcs on black), hence the high rates.
    static func outputSettings(width: Int, height: Int, options: FlightFilmOptions) -> [String: Any] {
        let isLarge = options.quality == .uhd
        let rate = (isLarge ? 36_000_000 : 13_000_000) * (options.isSmooth ? 3 : 2) / 2
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: rate,
            AVVideoExpectedSourceFrameRateKey: options.framesPerSecond,
            AVVideoMaxKeyFrameIntervalDurationKey: 2,
        ]
        if !isLarge { compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        return [
            // Every app takes H.264; at 4K only HEVC keeps the file a sensible size.
            AVVideoCodecKey: isLarge ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: compression,
        ]
    }

    private static func write(
        _ scene: FlightFilmScene, to url: URL, stop: StopFlag, progress: @Sendable (Double) -> Void
    ) throws {
        let options = scene.plan.options
        let renderer = try FlightFilmRenderer(plan: scene.plan, units: scene.units, outlines: scene.outlines,
                                              scale: options.quality.scale, graphics: FlightFilmGraphics.shared())
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        // Sharing apps can start reading before the whole file is there.
        writer.shouldOptimizeForNetworkUse = true
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: outputSettings(
            width: renderer.width, height: renderer.height, options: options))
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: FlightFilmRenderer.bufferAttributes(width: renderer.width, height: renderer.height))
        guard writer.canAdd(input) else { throw FlightFilmError.writer("input") }
        writer.add(input)
        guard writer.startWriting() else { throw FlightFilmError.writer(writer.error?.localizedDescription ?? "start") }
        writer.startSession(atSourceTime: .zero)

        let rate = options.framesPerSecond
        let count = max(Int((scene.plan.duration * Double(rate)).rounded()), 1)
        do {
            for index in 0..<count {
                try stop.check()
                while !input.isReadyForMoreMediaData {
                    try stop.check()
                    guard writer.status == .writing else { throw FlightFilmError.writer(writer.error?.localizedDescription ?? "stopped") }
                    Thread.sleep(forTimeInterval: 0.002)
                }
                try autoreleasepool {
                    guard let pool = adaptor.pixelBufferPool else { throw FlightFilmError.writer("pool") }
                    var made: CVPixelBuffer?
                    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
                    guard let buffer = made else { throw FlightFilmError.buffer }
                    try renderer.draw(at: Double(index) / Double(rate), into: buffer)
                    guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(rate))) else {
                        throw FlightFilmError.writer(writer.error?.localizedDescription ?? "append")
                    }
                }
                if index % 8 == 0 { progress(Double(index) / Double(count)) }
            }
        } catch {
            writer.cancelWriting()
            throw error
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(count), timescale: CMTimeScale(rate)))
        let finished = DispatchSemaphore(value: 0)
        writer.finishWriting { finished.signal() }
        finished.wait()
        guard writer.status == .completed else { throw FlightFilmError.writer(writer.error?.localizedDescription ?? "finish") }
        progress(1)
    }
}
