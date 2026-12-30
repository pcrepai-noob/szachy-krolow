import GameFlow
import RealityKit
import UIKit

@MainActor
final class BattlefieldWeather {
    let root = Entity()
    private var clouds: [(entity: Entity, origin: SIMD3<Float>, phase: Float)] = []
    private var elapsed: Float = 0

    func build(fog: BattlefieldTheme.Fog? = nil) async throws {
        root.name = "battlefield-weather"
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-noFogSheets") { return }
        #endif
        // Keep every wisp beyond both cameras and the front ranks, including its full width.
        let texture = try await fogTexture(tint: fog?.color ?? [0.77, 0.81, 0.82])
        let origins: [SIMD3<Float>] = [
            [-24, 1.2, -28], [24, 1.2, -28], [-24, 1.2, 28], [24, 1.2, 28],
            [0, 1.8, -36], [0, 1.8, 36]
        ]
        for (index, origin) in origins.enumerated() {
            var material = UnlitMaterial()
            material.color = .init(tint: .white, texture: .init(texture))
            material.blending = .transparent(opacity: .init(floatLiteral: min(1, 0.10 * (fog?.strength ?? 1))))
            material.faceCulling = .none
            let cloud = ModelEntity(mesh: .generatePlane(width: index < 4 ? 22 : 36,
                                                          height: index < 4 ? 4.8 : 8), materials: [material])
            cloud.look(at: [0, origin.y, 0], from: origin, relativeTo: root)
            cloud.components.set(DynamicLightShadowComponent(castsShadow: false))
            root.addChild(cloud)
            clouds.append((cloud, origin, Float(index) * 1.7))
        }
    }

    func update(deltaTime: TimeInterval, cameraPosition: SIMD3<Float>) {
        elapsed += Float(min(deltaTime, 0.1))
        for cloud in clouds {
            cloud.entity.position = cloud.origin + [sin(elapsed * 0.08 + cloud.phase) * 1.8,
                                                    sin(elapsed * 0.06 + cloud.phase) * 0.12,
                                                    cos(elapsed * 0.07 + cloud.phase) * 0.6]
            // Use the nearest edge, rather than the centre of a wide sheet, for both cameras.
            let bounds = cloud.entity.visualBounds(relativeTo: nil)
            let nearest = simd_clamp(cameraPosition, bounds.min, bounds.max)
            let distance = simd_distance(cameraPosition, nearest)
            let fraction = ((distance - 12) / 6).clamped(to: 0...1)
            cloud.entity.components.set(OpacityComponent(opacity: fraction * fraction * (3 - 2 * fraction)))
            cloud.entity.isEnabled = distance > 12
        }
    }

    private func fogTexture(tint: SIMD3<Float>) async throws -> TextureResource {
        let size = 128
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { context in
            for y in 0..<size {
                for x in 0..<size {
                    let u = (Float(x) / Float(size - 1) - 0.5) * 2
                    let v = (Float(y) / Float(size - 1) - 0.5) * 2
                    let edge = pow(max(0, 1 - u * u - v * v), 2)
                    // Several smooth frequencies give soft wisps without image files or runtime blur.
                    let noise = 0.50 + 0.18 * sin(u * 9 + sin(v * 7))
                        + 0.12 * sin(v * 15 + u * 11) + 0.08 * cos(u * 23 - v * 17)
                    context.cgContext.setFillColor(UIColor(red: CGFloat(tint.x), green: CGFloat(tint.y), blue: CGFloat(tint.z),
                                                          alpha: CGFloat(edge * noise)).cgColor)
                    context.cgContext.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        guard let cgImage = image.cgImage else { throw CocoaError(.coderInvalidValue) }
        return try await TextureResource(image: cgImage, options: .init(semantic: .color))
    }
}
