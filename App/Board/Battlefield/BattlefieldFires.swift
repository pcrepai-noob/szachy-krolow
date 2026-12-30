import RealityKit
import UIKit

@MainActor
final class BattlefieldFires {
    let root = Entity()
    private var emitters: [Entity] = []
    private var lights: [FireLight] = []
    private var motionEnabled = true
    private var lightIntensity: Float = 650
    private var elapsed: Float = 0

    private struct FireLight {
        let entity: PointLight
        let phase: Float
        var noise: Float = 0
        var targetNoise: Float = 0
        var noiseTime: Float = 0
    }

    func build(at points: [SIMD3<Float>], dynamicLights: Bool = true) async {
        root.name = "battlefield-fires"
        guard !points.isEmpty else { return }
        let texture = await particleTexture()
        // The shallow bowls in the new theme are close to the back ranks.
        lightIntensity = (points.first?.y ?? 2) < 1 ? 270 : 650
        for (index, point) in points.enumerated() {
            for sparks in [false, true] {
                var particles = ParticleEmitterComponent()
                particles.emitterShape = .sphere
                particles.emitterShapeSize = [0.18, 0.06, 0.18]
                particles.birthDirection = .world
                particles.emissionDirection = [0, 1, 0]
                particles.speed = sparks ? 1.15 : 0.65
                particles.speedVariation = 0.2
                particles.timing = .repeating(warmUp: 0.6, emit: .init(duration: 1))
                particles.mainEmitter.birthRate = sparks ? 3 : 20
                particles.mainEmitter.lifeSpan = sparks ? 1.1 : 0.55
                particles.mainEmitter.size = sparks ? 0.035 : 0.26
                particles.mainEmitter.sizeVariation = sparks ? 0.01 : 0.08
                particles.mainEmitter.sizeMultiplierAtEndOfLifespan = 0.1
                particles.mainEmitter.spreadingAngle = sparks ? 0.45 : 0.18
                particles.mainEmitter.acceleration = sparks ? [0, -0.25, 0] : [0, 0.35, 0]
                particles.mainEmitter.noiseStrength = sparks ? 0.03 : 0.12
                particles.mainEmitter.noiseScale = 0.4
                particles.mainEmitter.noiseAnimationSpeed = 0.8
                particles.mainEmitter.stretchFactor = sparks ? 1.5 : 2
                particles.mainEmitter.image = texture
                particles.mainEmitter.blendMode = .additive
                particles.mainEmitter.opacityCurve = .linearFadeOut
                particles.mainEmitter.isLightingEnabled = false
                particles.mainEmitter.color = .evolving(
                    start: .single(UIColor(red: 1, green: 0.72, blue: 0.18, alpha: 1)),
                    end: .single(UIColor(red: 0.9, green: 0.16, blue: 0.015, alpha: 0)))
                particles.simulationState = motionEnabled ? .play : .pause
                let emitter = Entity()
                emitter.name = "fire-\(index)-\(sparks ? "sparks" : "flame")"
                emitter.position = point
                emitter.components.set(particles)
                root.addChild(emitter)
                emitters.append(emitter)
            }
            // Reserve one of four dynamic lights for the sun. Duels reduce this budget further.
            if dynamicLights && index < 3 {
                let light = PointLight()
                light.name = "fire-light-\(index)"
                light.position = point + [0, 0.12, 0]
                light.light.color = UIColor(red: 1, green: 0.48, blue: 0.12, alpha: 1)
                light.light.intensity = lightIntensity
                light.light.attenuationRadius = 4.5
                root.addChild(light)
                lights.append(FireLight(entity: light, phase: Float(index) * 2.4))
            }
        }
    }

    func setMotionEnabled(_ enabled: Bool) {
        motionEnabled = enabled
        for emitter in emitters {
            guard var particles = emitter.components[ParticleEmitterComponent.self] else { continue }
            particles.simulationState = enabled ? .play : .pause
            emitter.components.set(particles)
        }
    }

    func update(deltaTime: TimeInterval, lightBudget: Int) {
        for index in lights.indices { lights[index].entity.isEnabled = index < lightBudget }
        guard motionEnabled else { return }
        let delta = Float(min(deltaTime, 0.1))
        elapsed += delta
        for index in lights.indices {
            lights[index].noiseTime -= delta
            if lights[index].noiseTime <= 0 {
                lights[index].targetNoise = Float.random(in: -1...1)
                lights[index].noiseTime = Float.random(in: 0.08...0.18)
            }
            lights[index].noise += (lights[index].targetNoise - lights[index].noise) * min(1, delta * 14)
            let light = lights[index]
            light.entity.light.intensity = lightIntensity * (0.88 + 0.12 * sin(elapsed * 9 + light.phase) + 0.12 * light.noise)
        }
    }

    private func particleTexture() async -> TextureResource? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32), format: format).image { context in
            let colors = [UIColor.white.cgColor, UIColor.white.withAlphaComponent(0).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                context.cgContext.drawRadialGradient(gradient, startCenter: CGPoint(x: 16, y: 16), startRadius: 0,
                                                     endCenter: CGPoint(x: 16, y: 16), endRadius: 16, options: [])
            }
        }
        guard let cgImage = image.cgImage else { return nil }
        return try? await TextureResource(image: cgImage, options: .init(semantic: .color))
    }
}
