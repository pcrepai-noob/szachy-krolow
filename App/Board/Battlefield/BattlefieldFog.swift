import Foundation
import GameFlow
import Metal
import MetalPerformanceShaders
import RealityKit

/// iOS 26 RealityView depth post-processing; the playable plaza stays before the fog's near limit.
struct BattlefieldFog: PostProcessEffect {
    let camera: FogCamera
    let strength: Float
    let groundY: Float
    let firstFrame: ArenaFrameProbe?
    private var pipeline: (any MTLComputePipelineState)?
    // Cinematic look on top of the fog: bloom (bright pass -> blur) and a final grade.
    private var brightPipeline: (any MTLComputePipelineState)?
    private var gradePipeline: (any MTLComputePipelineState)?
    private let res = LookResources()
    /// 1 when shader writes to sRGB textures are stored raw (measured on the Intel Mac simulator).
    /// Then the shaders encode sRGB themselves; GPUs that convert on write keep the original path.
    private var encodeSRGB: UInt32 = 0
    private var frame: UInt32 = 0
    private let lookEnabled: Bool = {
        #if DEBUG
        return !ProcessInfo.processInfo.arguments.contains("-classicLook")
        #else
        return true
        #endif
    }()
    #if DEBUG
    private var loggedDepth = false
    #endif

    init(camera: FogCamera, strength: Float = 1, groundY: Float = -0.03, firstFrame: ArenaFrameProbe? = nil) {
        self.firstFrame = firstFrame
        self.camera = camera
        self.strength = strength
        self.groundY = groundY
    }

    mutating func prepare(for device: any MTLDevice) {
        pipeline = nil
        do {
            // Compile once at scene setup; no external shader tools or assets are required.
            let library = try device.makeLibrary(source: Self.shader, options: nil)
            guard let function = library.makeFunction(name: "battlefieldFog"),
                  let probe = library.makeFunction(name: "srgbWriteProbe"),
                  let raw = Self.storesRawSRGB(device: device, probe: try device.makeComputePipelineState(function: probe))
            else { return } // An unreliable write leaves the existing blit path active.
            encodeSRGB = raw ? 1 : 0
            pipeline = try device.makeComputePipelineState(function: function)
            if let bright = library.makeFunction(name: "bloomBright"), let grade = library.makeFunction(name: "cinemaGrade") {
                brightPipeline = try device.makeComputePipelineState(function: bright)
                gradePipeline = try device.makeComputePipelineState(function: grade)
                res.blur = MPSImageGaussianBlur(device: device, sigma: 7)
            }
        } catch {
            #if DEBUG
            print("Battlefield depth fog unavailable: \(error); retaining fog sheets")
            #endif
        }
    }

    mutating func postProcess(context: borrowing PostProcessEffectContext<any MTLCommandBuffer>) {
        firstFrame?.sample(context, camera: camera)
        guard let pipeline, let encoder = context.commandBuffer.makeComputeCommandEncoder() else {
            // Preserve the rendered scene if this device cannot compile the optional depth effect.
            if let blit = context.commandBuffer.makeBlitCommandEncoder() {
                blit.copy(from: context.sourceColorTexture, to: context.targetColorTexture)
                blit.endEncoding()
            }
            return
        }
        var inverseProjection = context.projection.inverse
        var cameraToWorld = camera.matrix
        // The long lens moves above the fog. Free cameras do not exceed 29 units.
        let atmosphere = min(Float(1), max(0, (35 - cameraToWorld.columns.3.y) / 6))
        var haze = camera.haze * strength * atmosphere
        var tint = camera.tint
        var groundY = groundY
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-fogDebug") { haze = -1 }
        #endif
        let target = context.targetColorTexture
        let look = lookEnabled && brightPipeline != nil && gradePipeline != nil && res.blur != nil
            && prepareLookTextures(like: target, device: context.device)
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(context.sourceColorTexture, index: 0)
        encoder.setTexture(context.sourceDepthTexture, index: 1)
        encoder.setTexture(look ? res.fogged! : target, index: 2)
        encoder.setBytes(&inverseProjection, length: MemoryLayout<simd_float4x4>.stride, index: 0)
        encoder.setBytes(&cameraToWorld, length: MemoryLayout<simd_float4x4>.stride, index: 1)
        encoder.setBytes(&haze, length: MemoryLayout<Float>.stride, index: 2)
        encoder.setBytes(&tint, length: MemoryLayout<SIMD3<Float>>.stride, index: 3)
        encoder.setBytes(&groundY, length: MemoryLayout<Float>.stride, index: 4)
        var encode = encodeSRGB
        encoder.setBytes(&encode, length: MemoryLayout<UInt32>.stride, index: 5)
        var duelDistance = camera.duelDistance
        encoder.setBytes(&duelDistance, length: MemoryLayout<Float>.stride, index: 6)
        let width = pipeline.threadExecutionWidth
        let height = min(8, pipeline.maxTotalThreadsPerThreadgroup / width)
        encoder.dispatchThreads(MTLSize(width: context.targetColorTexture.width,
                                       height: context.targetColorTexture.height, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: width, height: height, depth: 1))
        encoder.endEncoding()
        if look, let fogged = res.fogged, let bloomA = res.bloomA, let bloomB = res.bloomB,
           let brightPipeline, let gradePipeline, let blur = res.blur {
            // bright pass at half resolution, blur, then composite + grade into the target
            if let e = context.commandBuffer.makeComputeCommandEncoder() {
                e.setComputePipelineState(brightPipeline)
                e.setTexture(fogged, index: 0); e.setTexture(bloomA, index: 1)
                e.dispatchThreads(MTLSize(width: bloomA.width, height: bloomA.height, depth: 1),
                                  threadsPerThreadgroup: MTLSize(width: width, height: height, depth: 1))
                e.endEncoding()
            }
            blur.encode(commandBuffer: context.commandBuffer, sourceTexture: bloomA, destinationTexture: bloomB)
            if let e = context.commandBuffer.makeComputeCommandEncoder() {
                frame &+= 1
                var seed = frame
                e.setComputePipelineState(gradePipeline)
                e.setTexture(fogged, index: 0); e.setTexture(bloomB, index: 1); e.setTexture(target, index: 2)
                e.setBytes(&seed, length: MemoryLayout<UInt32>.stride, index: 0)
                var encode = encodeSRGB
                e.setBytes(&encode, length: MemoryLayout<UInt32>.stride, index: 1)
                e.dispatchThreads(MTLSize(width: target.width, height: target.height, depth: 1),
                                  threadsPerThreadgroup: MTLSize(width: width, height: height, depth: 1))
                e.endEncoding()
            }
        }
        #if DEBUG
        if !loggedDepth {
            loggedDepth = true
            print("Battlefield fog: color=\(context.sourceColorTexture.pixelFormat.rawValue)->\(context.targetColorTexture.pixelFormat.rawValue) depth=\(context.sourceDepthTexture.pixelFormat.rawValue) \(context.sourceDepthTexture.width)x\(context.sourceDepthTexture.height); projection=\(context.projection)")
            logDepthSamples(context: context)
        }
        #endif
    }

    /// Writes linear 0.5 to a 1x1 sRGB texture and reads the stored byte back once at setup:
    /// about 188 means the GPU encodes on write, about 128 means the value was stored raw.
    private static func storesRawSRGB(device: any MTLDevice, probe: any MTLComputePipelineState) -> Bool? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: 1, height: 1, mipmapped: false)
        descriptor.usage = [.shaderWrite, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor), let queue = device.makeCommandQueue(),
              let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeComputeCommandEncoder() else { return nil }
        encoder.setComputePipelineState(probe)
        encoder.setTexture(texture, index: 0)
        encoder.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        guard buffer.status == .completed else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        texture.getBytes(&pixel, bytesPerRow: 4, from: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0)
        #if DEBUG
        print("Battlefield fog: sRGB write probe stored \(pixel)")
        #endif
        if pixel.prefix(3).allSatisfy({ (124...132).contains($0) }) { return true }
        if pixel.prefix(3).allSatisfy({ (184...192).contains($0) }) { return false }
        return nil
    }

    /// Intermediate textures for the look passes, recreated only when the drawable size changes.
    private func prepareLookTextures(like target: any MTLTexture, device: any MTLDevice) -> Bool {
        if let fogged = res.fogged, fogged.width == target.width, fogged.height == target.height { return res.bloomA != nil && res.bloomB != nil }
        let full = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: target.pixelFormat, width: target.width,
                                                            height: target.height, mipmapped: false)
        full.usage = [.shaderRead, .shaderWrite]; full.storageMode = .private
        let half = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: max(1, target.width / 2),
                                                            height: max(1, target.height / 2), mipmapped: false)
        half.usage = [.shaderRead, .shaderWrite]; half.storageMode = .private
        res.fogged = device.makeTexture(descriptor: full)
        res.bloomA = device.makeTexture(descriptor: half)
        res.bloomB = device.makeTexture(descriptor: half)
        return res.fogged != nil && res.bloomA != nil && res.bloomB != nil
    }

    #if DEBUG
    // The buffer is read by the CPU only after this command buffer finishes writing it.
    private struct DepthReadback: @unchecked Sendable {
        let buffer: any MTLBuffer
    }

    private func logDepthSamples(context: borrowing PostProcessEffectContext<any MTLCommandBuffer>) {
        let depth = context.sourceDepthTexture
        let combined = depth.pixelFormat == .depth32Float_stencil8
        guard depth.pixelFormat == .depth32Float || depth.pixelFormat == .r32Float || combined,
              let samples = context.device.makeBuffer(length: 3 * 256, options: .storageModeShared),
              let blit = context.commandBuffer.makeBlitCommandEncoder() else { return }
        for index in 0..<3 {
            blit.copy(from: depth, sourceSlice: 0, sourceLevel: 0,
                      sourceOrigin: MTLOrigin(x: depth.width / 2, y: depth.height * (index + 1) / 4, z: 0),
                      sourceSize: MTLSize(width: 1, height: 1, depth: 1), to: samples,
                      destinationOffset: index * 256, destinationBytesPerRow: 256, destinationBytesPerImage: 256,
                      options: combined ? .depthFromDepthStencil : [])
        }
        blit.endEncoding()
        let readback = DepthReadback(buffer: samples)
        context.commandBuffer.addCompletedHandler { _ in
            let values = (0..<3).map { readback.buffer.contents().load(fromByteOffset: $0 * 256, as: Float.self) }
            print("Battlefield fog depth at center x, y=25/50/75%: \(values)")
        }
    }
    #endif

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    float3 storedColor(float3 c, uint encode) {
        if (encode == 0) return c;
        c = saturate(c);
        return select(1.055 * pow(c, float3(1.0 / 2.4)) - 0.055, c * 12.92, c <= 0.0031308);
    }
    kernel void srgbWriteProbe(texture2d<float, access::write> t [[texture(0)]], uint2 p [[thread_position_in_grid]]) {
        t.write(float4(0.5, 0.5, 0.5, 1), p);
    }
    float battlefieldHaze(float distance, float cameraHeight, float rayY) {
        // One finite atmosphere for ground and sky. Its density tapers with height,
        // so sky pixels approach the same horizon haze without a hard depth switch.
        float travel = max(0.0, min(distance, 180.0) - 31.0);
        if (travel <= 0.0) return 0.0;
        float density = 0.0;
        for (int step = 0; step < 8; ++step) {
            float alongRay = 31.0 + travel * (float(step) + 0.5) / 8.0;
            float height = max(0.0, cameraHeight + rayY * alongRay);
            density += exp(-height * 0.12);
        }
        return 0.6 * (1.0 - exp(-travel * density / 8.0 * 0.04));
    }
    kernel void battlefieldFog(texture2d<float, access::read> color [[texture(0)]],
                               depth2d<float, access::read> depth [[texture(1)]],  // depth32Float_stencil8: must be read as depth2d, texture2d reads 0
                               texture2d<float, access::write> output [[texture(2)]],
                               constant float4x4 &inverseProjection [[buffer(0)]],
                               constant float4x4 &cameraToWorld [[buffer(1)]],
                               constant float &hazeScale [[buffer(2)]],
                               constant float3 &tint [[buffer(3)]],
                               constant float &groundY [[buffer(4)]],
                               constant uint &encode [[buffer(5)]],
                               constant float &duelDistance [[buffer(6)]],
                               uint2 pixel [[thread_position_in_grid]]) {
        uint2 size(output.get_width(), output.get_height());
        if (any(pixel >= size)) return;
        float2 uv = (float2(pixel) + 0.5) / float2(size);
        uint2 sourcePixel = min(uint2(uv * float2(color.get_width(), color.get_height())),
                               uint2(color.get_width() - 1, color.get_height() - 1));
        uint2 depthPixel = min(uint2(uv * float2(depth.get_width(), depth.get_height())),
                              uint2(depth.get_width() - 1, depth.get_height() - 1));
        float4 source = color.read(sourcePixel);
        float sampleDepth = depth.read(depthPixel);
        // The inverse of the supplied projection also handles reverse-Z; do not remap depth to [-1, 1].
        float2 ndc = float2(uv.x * 2 - 1, 1 - uv.y * 2);
        float4 view = inverseProjection * float4(ndc, sampleDepth, 1);
        float sceneDistance = length(view.xyz) / max(abs(view.w), 0.00001);
        // The terrain's base plane gives an upper bound for visible slabs/figures,
        // and a fallback for cleared or unavailable scene depth.
        // A far/zero depth sample must never fog a nearby plaza as if it were the horizon.
        float4 rayPoint = inverseProjection * float4(ndc, 0.5, 1);
        float3 ray = (cameraToWorld * float4(normalize(rayPoint.xyz / rayPoint.w), 0)).xyz;
        float groundDistance = ray.y < -0.00001 ? max(0.0, (groundY - cameraToWorld[3].y) / ray.y) : 180.0;
        bool hasDepth = sampleDepth > 0.000001 && sampleDepth < 0.999999 && isfinite(sceneDistance);
        float distance = hasDepth ? min(sceneDistance, groundDistance) : groundDistance;
        float haze = battlefieldHaze(distance, cameraToWorld[3].y, ray.y) * hazeScale;
        // Without scene depth (measured: the simulator delivers 0 everywhere) a pixel near or above the
        // horizon may be distant ground/sky or a figure standing close. From the usual high camera the
        // figures sit well below the horizon; from a low one (orbit near the ground) they cross it and the
        // haze would cut them with a pale band, so a low camera gets no distance haze at all.
        if (!hasDepth) haze *= smoothstep(2.0, 4.0, cameraToWorld[3].y);
        if (duelDistance > 0.0 && hasDepth) {
            float background = smoothstep(duelDistance + 1.35, duelDistance + 5.5, sceneDistance);
            haze = max(haze, background * 0.50 * hazeScale);
            if (background > 0.0) {
                int2 p = int2(sourcePixel);
                int2 last = int2(color.get_width(), color.get_height()) - 1;
                float3 soft = float3(0);
                for (int i = 0; i < 8; ++i) {
                    float a = float(i) * 2.4;
                    int2 offset = int2(float2(cos(a), sin(a)) * sqrt(float(i + 1)) * 1.6);
                    soft += color.read(uint2(clamp(p + offset, int2(0), last))).rgb;
                }
                source.rgb = mix(source.rgb, soft / 8.0, background * 0.85);
            }
        }
        if (hazeScale < -0.5) {  // DEBUG view (-fogDebug): red = depth sample (x100), green = depth accepted
            output.write(float4(storedColor(float3(saturate(sampleDepth * 100.0), hasDepth ? 1.0 : 0.0, saturate(sceneDistance / 30.0)), encode), 1), pixel);
            return;
        }
        output.write(float4(storedColor(mix(source.rgb, tint, saturate(haze)), encode), source.a), pixel);
    }

    // Bloom bright pass: half resolution, soft threshold on luminance (fire, sun glints, sky glow).
    kernel void bloomBright(texture2d<float, access::read> src [[texture(0)]],
                            texture2d<float, access::write> dst [[texture(1)]],
                            uint2 p [[thread_position_in_grid]]) {
        if (p.x >= dst.get_width() || p.y >= dst.get_height()) return;
        uint2 q = min(p * 2, uint2(src.get_width() - 2, src.get_height() - 2));
        float3 c = (src.read(q).rgb + src.read(q + uint2(1, 0)).rgb + src.read(q + uint2(0, 1)).rgb
                    + src.read(q + uint2(1, 1)).rgb) * 0.25;
        float l = dot(c, float3(0.2126, 0.7152, 0.0722));
        float knee = smoothstep(0.62, 1.1, l);
        dst.write(float4(c * knee, 1), p);
    }

    // Final grade: bloom, filmic S-curve, split toning, gentle saturation, vignette, fine grain.
    kernel void cinemaGrade(texture2d<float, access::read> src [[texture(0)]],
                            texture2d<float, access::sample> bloom [[texture(1)]],
                            texture2d<float, access::write> dst [[texture(2)]],
                            constant uint &seed [[buffer(0)]],
                            constant uint &encode [[buffer(1)]],
                            uint2 p [[thread_position_in_grid]]) {
        if (p.x >= dst.get_width() || p.y >= dst.get_height()) return;
        constexpr sampler lin(filter::linear, address::clamp_to_edge);
        float2 uv = (float2(p) + 0.5) / float2(dst.get_width(), dst.get_height());
        float4 s = src.read(p);
        float3 c = s.rgb + bloom.sample(lin, uv).rgb * 0.16;
        // filmic S-curve around mid grey (deeper shadows, rolled highlights)
        c = max(c, 0.0);
        // The input has already been exposed by RealityKit. Keep middle grey
        // stable and only compress the shoulder above 0.8.
        float3 high = max(c - 0.8, 0.0);
        c = min(c, 0.8) + high / (1.0 + high * 5.0);
        c = mix(c, smoothstep(0.0, 1.0, c), 0.10);
        float l = dot(c, float3(0.2126, 0.7152, 0.0722));
        // split toning: cool shadows, warm highlights
        float3 shadowTint = float3(0.93, 0.98, 1.06), highTint = float3(1.06, 1.0, 0.92);
        c *= mix(shadowTint, highTint, smoothstep(0.15, 0.75, l));
        c = mix(float3(l), c, 1.04);
        // vignette
        float2 d = uv - 0.5; d.x *= 0.75;
        c *= 1.0 - smoothstep(0.32, 0.85, length(d)) * 0.38;
        // grain
        uint h = (p.x * 1973u + p.y * 9277u + seed * 26699u) | 1u; h ^= h << 13; h ^= h >> 17; h ^= h << 5;
        c += (float(h & 1023u) / 1023.0 - 0.5) * 0.003;
        dst.write(float4(storedColor(saturate(c), encode), s.a), p);
    }
    """
}

/// GPU resources of the look passes; touched only from the render thread inside postProcess.
private final class LookResources: @unchecked Sendable {
    var blur: MPSImageGaussianBlur?
    var fogged: (any MTLTexture)?
    var bloomA: (any MTLTexture)?
    var bloomB: (any MTLTexture)?
}

/// Read the board and armour from completed GPU frames, even when depth is unavailable.
/// Only active during initial loading. The render and completion queues share the gate.
final class ArenaFrameProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var gate = ArenaReadiness()
    private let points: [SIMD3<Float>]
    var ready: Bool { lock.withLock { gate.ready } }

    init(points: [SIMD3<Float>]) { self.points = points }

    func sample(_ context: borrowing PostProcessEffectContext<any MTLCommandBuffer>, camera: FogCamera) {
        guard !ready else { return }
        let color = context.sourceColorTexture
        let half = color.pixelFormat == .rgba16Float
        let stride = half ? 8 : 4
        let edge = 8, row = 256
        guard color.width >= edge, color.height >= edge,
              let samples = context.device.makeBuffer(length: points.count * edge * row, options: .storageModeShared),
              let blit = context.commandBuffer.makeBlitCommandEncoder() else { return }
        let projection = context.projection * camera.matrix.inverse
        for (i, point) in points.enumerated() {
            let p = projection * SIMD4<Float>(point, 1)
            let x = Int((0.5 + 0.5 * p.x / p.w) * Float(color.width))
            let y = Int((0.5 - 0.5 * p.y / p.w) * Float(color.height))
            let origin = MTLOrigin(x: min(color.width - edge, max(0, x - edge / 2)),
                                   y: min(color.height - edge, max(0, y - edge / 2)), z: 0)
            blit.copy(from: color, sourceSlice: 0, sourceLevel: 0, sourceOrigin: origin,
                      sourceSize: MTLSize(width: edge, height: edge, depth: 1), to: samples,
                      destinationOffset: i * edge * row, destinationBytesPerRow: row, destinationBytesPerImage: edge * row)
        }
        blit.endEncoding()
        let readback = Readback(buffer: samples)
        context.commandBuffer.addCompletedHandler { [self] buffer in
            guard buffer.status == .completed, !ready else { return }
            var board = [UInt8](), figures = [UInt8]()
            for (i, point) in points.enumerated() {
                var brightest: UInt8 = 0
                for y in 0..<edge {
                    for x in 0..<edge {
                        let data = readback.buffer.contents() + (i * edge + y) * row + x * stride
                        for channel in 0..<3 {
                            if half {
                                let value = Float(data.load(fromByteOffset: channel * 2, as: Float16.self))
                                brightest = max(brightest, UInt8(sqrt(min(1, max(0, value))) * 255))
                            } else {
                                brightest = max(brightest, data.load(fromByteOffset: channel, as: UInt8.self))
                            }
                        }
                    }
                }
                if point.y == 0 { board.append(brightest) } else { figures.append(brightest) }
            }
            lock.withLock { gate.rendered(board: board, figures: figures) }
        }
    }

    private struct Readback: @unchecked Sendable {
        let buffer: any MTLBuffer
    }
}
