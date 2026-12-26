import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import Metal
import QuartzCore

enum FlightFilmError: Error, Equatable {
    case noGraphics
    case missingPicture(String)
    case buffer
    case draw(String)
    case writer(String)
}

/// The device, the compiled shaders, and the Earth pictures. One for as long as any flight
/// video screen or export is using it; the pictures (up to 90 MB each on the graphics chip)
/// go with the last of them.
final class FlightFilmGraphics: @unchecked Sendable {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let globe: MTLRenderPipelineState
    let lines: MTLRenderPipelineState
    let overlay: MTLRenderPipelineState

    private let lock = NSLock()
    private var pictures: [Picture: MTLTexture] = [:]

    enum Picture: Hashable, Sendable {
        case night, day
        var files: [String] { self == .night ? ["GlobeNightWest", "GlobeNightEast"] : ["GlobeDayWest", "GlobeDayEast"] }
    }

    private static let sharedLock = NSLock()
    private static weak var current: FlightFilmGraphics?

    /// The one in use, or a new one. Compiles the shaders: not for the main thread.
    static func shared() throws -> FlightFilmGraphics {
        sharedLock.lock()
        defer { sharedLock.unlock() }
        if let current { return current }
        let made = try FlightFilmGraphics()
        current = made
        return made
    }

    private init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw FlightFilmError.noGraphics }
        self.device = device
        self.queue = queue
        let library = try device.makeLibrary(source: FlightFilmShaders.source, options: nil)
        func pipeline(_ vertex: String, _ fragment: String, blend: (MTLRenderPipelineColorAttachmentDescriptor) -> Void) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let target: MTLRenderPipelineColorAttachmentDescriptor = descriptor.colorAttachments[0]
            target.pixelFormat = .bgra8Unorm
            blend(target)
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        globe = try pipeline("globeVertex", "globeFragment") { _ in }
        lines = try pipeline("lineVertex", "lineFragment") { target in
            // The brightest of overlapping pieces, see `FlightFilmLines`.
            target.isBlendingEnabled = true
            target.rgbBlendOperation = .max
            target.alphaBlendOperation = .max
            target.sourceRGBBlendFactor = .one
            target.destinationRGBBlendFactor = .one
            target.sourceAlphaBlendFactor = .one
            target.destinationAlphaBlendFactor = .one
        }
        overlay = try pipeline("globeVertex", "overlayFragment") { target in
            target.isBlendingEnabled = true
            target.sourceRGBBlendFactor = .one
            target.destinationRGBBlendFactor = .oneMinusSourceAlpha
            target.sourceAlphaBlendFactor = .one
            target.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
    }

    /// Reads the picture from the bundle the first time it is asked for.
    func picture(_ picture: Picture) throws -> MTLTexture {
        lock.lock()
        defer { lock.unlock() }
        if let ready = pictures[picture] { return ready }
        let made = try load(picture)
        pictures[picture] = made
        return made
    }

    /// Two bytes a pixel: the night needs only two channels, and the day is dithered down to
    /// 16 bits. In four bytes each would take 170 MB. The simulator's Metal ends the app when
    /// asked for the 16-bit format, so there the day keeps its four.
    private static func format(of picture: Picture) -> (pixel: MTLPixelFormat, bytes: Int) {
        if picture == .night { return (.rg8Unorm, 2) }
        #if targetEnvironment(simulator)
        return (.rgba8Unorm, 4)
        #else
        return (.b5g6r5Unorm, 2)
        #endif
    }

    private func load(_ picture: Picture) throws -> MTLTexture {
        let format = Self.format(of: picture)
        var texture: MTLTexture?
        for (index, name) in picture.files.enumerated() {
            try autoreleasepool {
                guard let url = Bundle.main.url(forResource: name, withExtension: "jpg"),
                      let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary) else {
                    throw FlightFilmError.missingPicture(name)
                }
                let width = image.width
                let height = image.height
                if texture == nil {
                    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                        pixelFormat: format.pixel, width: width * picture.files.count, height: height, mipmapped: true)
                    descriptor.usage = [.shaderRead]
                    descriptor.storageMode = .shared
                    guard let made = device.makeTexture(descriptor: descriptor) else { throw FlightFilmError.noGraphics }
                    texture = made
                }
                let bytesPerRow = width * 4
                // The picture's own color space on both sides, so the bytes come through as they are.
                guard let space = image.colorSpace, let context = CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: space,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                    let pixels = context.data else { throw FlightFilmError.buffer }
                context.interpolationQuality = .none
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                if format.bytes == 2 {
                    Self.pack(pixels.assumingMemoryBound(to: UInt8.self), width: width, height: height, as: picture)
                }
                texture?.replace(region: MTLRegionMake2D(index * width, 0, width, height), mipmapLevel: 0,
                                 withBytes: pixels, bytesPerRow: width * format.bytes)
            }
        }
        guard let texture, let buffer = queue.makeCommandBuffer(), let blit = buffer.makeBlitCommandEncoder() else { throw FlightFilmError.noGraphics }
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        return texture
    }

    /// Rewrites RGBX pixels in place as the texture's two bytes each.
    private static func pack(_ pixels: UnsafeMutablePointer<UInt8>, width: Int, height: Int, as picture: Picture) {
        // A 4 × 4 ordered dither, 0...15.
        let dither: [UInt16] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
        dither.withUnsafeBufferPointer { dither in
            pixels.withMemoryRebound(to: UInt16.self, capacity: width * height * 2) { words in
                for y in 0..<height {
                    for x in 0..<width {
                        let from = (y * width + x) * 4
                        let red = UInt16(pixels[from])
                        let green = UInt16(pixels[from + 1])
                        let blue = UInt16(pixels[from + 2])
                        if picture == .night {
                            // Little-endian: red is the first byte.
                            words[y * width + x] = red | blue << 8
                        } else {
                            let nudge = dither[(y & 3) * 4 + (x & 3)]
                            let r = min(red + nudge / 2, 255) >> 3
                            let g = min(green + nudge / 4, 255) >> 2
                            let b = min(blue + nudge / 2, 255) >> 3
                            words[y * width + x] = r << 11 | g << 5 | b
                        }
                    }
                }
            }
        }
    }
}

/// Draws one plan, a frame at a time, into pixel buffers: the globe and the lines with
/// Metal, then the plane and the words with Core Graphics on the same memory.
///
/// Not safe from two threads at once: the preview and the export each make their own and
/// call it from one queue.
final class FlightFilmRenderer: @unchecked Sendable {
    let plan: FlightFilmPlan
    let style: FlightFilmStyle
    /// Pixels per design point.
    let scale: Double
    let width: Int
    let height: Int

    private let graphics: FlightFilmGraphics
    private let lines: FlightFilmLines
    private let painter: FlightFilmPainter
    private let lineTexture: MTLTexture
    private let picture: MTLTexture
    private var segmentBuffer: MTLBuffer?
    private var textureCache: CVMetalTextureCache?
    private var pool: CVPixelBufferPool?

    init(
        plan: FlightFilmPlan, units: YearReviewUnits, outlines: [String: [[FlightFilmVector]]],
        scale: Double, graphics: FlightFilmGraphics
    ) throws {
        self.plan = plan
        self.graphics = graphics
        // Video needs even sides.
        width = Int((plan.layout.width * scale / 2).rounded()) * 2
        height = Int((plan.layout.height * scale / 2).rounded()) * 2
        self.scale = Double(width) / plan.layout.width
        style = FlightFilmStyle.make(plan.options)
        lines = FlightFilmLines(plan: plan, style: style, outlines: outlines)
        painter = FlightFilmPainter(plan: plan, style: style, units: units)
        picture = try graphics.picture(style.ground == .night ? .night : .day)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        guard let lineTexture = graphics.device.makeTexture(descriptor: descriptor) else { throw FlightFilmError.noGraphics }
        self.lineTexture = lineTexture
        CVMetalTextureCacheCreate(nil, nil, graphics.device, nil, &textureCache)
        CVPixelBufferPoolCreate(nil, nil, Self.bufferAttributes(width: width, height: height) as CFDictionary, &pool)
    }

    static func bufferAttributes(width: Int, height: Int) -> [String: Any] {
        [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ]
    }

    /// A finished frame in a buffer from the renderer's own pool.
    func frame(at time: Double) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        guard let pool else { throw FlightFilmError.buffer }
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard let buffer = made else { throw FlightFilmError.buffer }
        try draw(at: time, into: buffer)
        return buffer
    }

    func draw(at time: Double, into buffer: CVPixelBuffer) throws {
        let camera = plan.camera(at: time)
        try drawGlobe(at: time, camera: camera, into: buffer)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { throw FlightFilmError.buffer }
        // Design points, y down.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        painter.paint(at: time, camera: camera, in: context, scale: scale)
    }

    private func texture(of buffer: CVPixelBuffer) throws -> (CVMetalTexture, MTLTexture) {
        guard let textureCache else { throw FlightFilmError.buffer }
        var wrapped: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, textureCache, buffer, nil, .bgra8Unorm, width, height, 0, &wrapped)
        guard let wrapped, let texture = CVMetalTextureGetTexture(wrapped) else { throw FlightFilmError.buffer }
        return (wrapped, texture)
    }

    private func drawGlobe(at time: Double, camera: FlightFilmCamera, into buffer: CVPixelBuffer) throws {
        let (wrapped, target) = try texture(of: buffer)
        guard let commands = graphics.queue.makeCommandBuffer() else { throw FlightFilmError.noGraphics }

        let segments = lines.segments(at: time, camera: camera)
        var canvas = SIMD4<Float>(Float(plan.layout.width), Float(plan.layout.height), Float(scale), style.isGlowLight ? 1 : 0)
        let linePass = MTLRenderPassDescriptor()
        linePass.colorAttachments[0].texture = lineTexture
        linePass.colorAttachments[0].loadAction = .clear
        linePass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        linePass.colorAttachments[0].storeAction = .store
        guard let lineEncoder = commands.makeRenderCommandEncoder(descriptor: linePass) else { throw FlightFilmError.noGraphics }
        if !segments.isEmpty {
            let size = segments.count * MemoryLayout<FlightFilmSegment>.stride
            // One frame is finished before the next starts, so one buffer is enough.
            if (segmentBuffer?.length ?? 0) < size {
                segmentBuffer = graphics.device.makeBuffer(length: max(size * 2, 65_536), options: .storageModeShared)
            }
            if let segmentBuffer {
                segments.withUnsafeBytes { bytes in
                    if let base = bytes.baseAddress { segmentBuffer.contents().copyMemory(from: base, byteCount: size) }
                }
                lineEncoder.setRenderPipelineState(graphics.lines)
                lineEncoder.setVertexBuffer(segmentBuffer, offset: 0, index: 0)
                lineEncoder.setVertexBytes(&canvas, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
                lineEncoder.setFragmentBytes(&canvas, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
                lineEncoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: segments.count)
            }
        }
        lineEncoder.endEncoding()

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { throw FlightFilmError.noGraphics }
        var values = globeValues(camera: camera, time: time)
        encoder.setRenderPipelineState(graphics.globe)
        encoder.setFragmentBytes(&values, length: values.count * MemoryLayout<SIMD4<Float>>.stride, index: 0)
        encoder.setFragmentTexture(picture, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.setRenderPipelineState(graphics.overlay)
        encoder.setFragmentTexture(lineTexture, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        commands.commit()
        commands.waitUntilCompleted()
        withExtendedLifetime(wrapped) {}
        if let error = commands.error { throw FlightFilmError.draw(error.localizedDescription) }
    }

    /// The order `globeFragment` reads them in.
    private func globeValues(camera: FlightFilmCamera, time: Double) -> [SIMD4<Float>] {
        func pack(_ vector: FlightFilmVector, _ last: Double) -> SIMD4<Float> {
            SIMD4<Float>(Float(vector.x), Float(vector.y), Float(vector.z), Float(last))
        }
        func pack(_ color: FlightFilmColor, _ last: Double) -> SIMD4<Float> {
            SIMD4<Float>(Float(color.red), Float(color.green), Float(color.blue), Float(last))
        }
        let ground: Float = style.ground == .night ? 0 : style.ground == .day ? 1 : 2
        return [
            pack(camera.position, camera.lift), pack(camera.forward, FlightFilmLayout.focal),
            pack(camera.right, plan.layout.aspect), pack(camera.up, plan.layout.shiftRight),
            pack(style.ocean, style.cityStrength), pack(style.land, style.cityGlow),
            pack(style.relief, style.atmosphereInside), pack(style.cityLight, style.atmosphereOutside),
            pack(style.atmosphere, style.stars), pack(style.halo, style.edgeShade),
            pack(style.space, style.coastStrength), pack(style.coast, (time * 30).truncatingRemainder(dividingBy: 61) / 61),
            SIMD4<Float>(ground, Float(2 * scale), 0, 0),
        ]
    }

    /// Shows a finished frame on a Metal layer whose drawables are `width` × `height`.
    func present(_ buffer: CVPixelBuffer, on layer: CAMetalLayer) {
        guard let (wrapped, source) = try? texture(of: buffer), let drawable = layer.nextDrawable(),
              drawable.texture.width == width, drawable.texture.height == height,
              let commands = graphics.queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { return }
        blit.copy(from: source, to: drawable.texture)
        blit.endEncoding()
        commands.commit()
        // Shown only once the copy is whole (the simulator showed blocks of two frames
        // mixed), and the buffer may not go back to the pool before that either.
        commands.waitUntilCompleted()
        withExtendedLifetime((wrapped, buffer)) {}
        drawable.present()
    }

    /// A still, for tests and the share sheet.
    func image(at time: Double) throws -> CGImage {
        let buffer = try frame(at: time)
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ), let image = context.makeImage() else { throw FlightFilmError.buffer }
        return image
    }
}
