import ChessCore
import GameFlow
import RealityKit
import UIKit

@MainActor
enum BattlefieldEnvironment {
    static var themes: [BattlefieldTheme] {
        BattlefieldTheme.load(from: Bundle.main.resourceURL?.appendingPathComponent("scene/themes"))
    }

    static func load(theme: BattlefieldTheme?, arena: Bool) async throws
        -> (theme: BattlefieldTheme?, sky: EnvironmentResource, scenery: Entity?) {
        if arena {
            guard let theme, let board = Bundle.main.url(forResource: "board", withExtension: "usdz",
                                                         subdirectory: "scene/themes/grunwald-arena") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return (theme, try await sky(theme: theme), try await Entity(contentsOf: board))
        }
        if let theme {
            do {
                let scenery: Entity?
                if let name = theme.scenery, let url = theme.resourceURL(name) {
                    scenery = try await Entity(contentsOf: url)
                } else { scenery = nil }
                return (theme, try await sky(theme: theme), scenery)
            } catch {
                #if DEBUG
                print("Battlefield theme \(theme.id) unavailable: \(error); using legacy environment")
                #endif
            }
        }
        return (nil, try await sky(), nil)
    }

    private static func sky(theme: BattlefieldTheme? = nil) async throws -> EnvironmentResource {
        let url: URL?
        if let theme { url = theme.resourceURL(theme.sky) }
        else { url = Bundle.main.url(forResource: "sky", withExtension: "jpg", subdirectory: "scene") }
        guard let url,
              let image = UIImage(contentsOfFile: url.path)?.cgImage else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return try await EnvironmentResource(equirectangular: image)
    }

    static func arenaSun(_ human: Side) -> SIMD3<Float> {
        human == .white ? [-13, 17, -3] : [13, 17, 3]
    }

    static func orientArenaLights(human: Side, in root: Entity) {
        root.findEntity(named: "arena-sun")?.look(at: .zero, from: arenaSun(human), relativeTo: root)
        let rim: SIMD3<Float> = human == .white ? [9, 7, -14] : [-9, 7, 14]
        root.findEntity(named: "arena-rim")?.look(at: .zero, from: rim, relativeTo: root)
    }

    static func lighting(environment: EnvironmentResource, human: Side, theme: BattlefieldTheme?,
                         clear: Bool, arena: Bool, in root: Entity) -> Entity {
        let sun = DirectionalLight()
        root.addChild(sun)
        if arena {
            sun.name = "arena-sun"
            sun.light.color = UIColor(red: 1, green: 0.90, blue: 0.78, alpha: 1)
            sun.light.intensity = 6_200
            // Fixed on the board for every camera. The outer step spans ±5.11.
            sun.shadow = .init(shadowProjection: .fixed(zNear: 12, zFar: 30, orthographicScale: 7.25), depthBias: 0.6)
            let rim = DirectionalLight()
            rim.name = "arena-rim"
            rim.light.color = UIColor(red: 0.62, green: 0.76, blue: 1, alpha: 1)
            rim.light.intensity = 3_200
            root.addChild(rim)
            orientArenaLights(human: human, in: root)
        } else {
            let color = theme?.sun.color ?? [1, 0.80, 0.61]
            sun.light.color = UIColor(red: CGFloat(color.x), green: CGFloat(color.y), blue: CGFloat(color.z), alpha: 1)
            sun.light.intensity = (theme?.sun.intensity ?? 6_000) * (clear ? 0.66 : 1)
            sun.shadow = .init(shadowProjection: .fixed(zNear: 0.1, zFar: 90, orthographicScale: 20), depthBias: 0.015)
            var direction = theme?.sun.from ?? [-14, 7, human == .white ? -28 : 28]
            if clear { direction.y = max(direction.y, 34) }
            sun.look(at: .zero, from: direction, relativeTo: root)
        }
        let ambient = Entity()
        let exponent = (theme?.ibl ?? 1.3) + (arena ? -0.35 : clear ? 0.56 : 0)
        ambient.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: exponent))
        root.addChild(ambient)
        return ambient
    }

    static func camera(human: Side) -> PerspectiveCamera {
        let camera = PerspectiveCamera()
        camera.camera.fieldOfViewOrientation = .horizontal
        OrbitCamera.initial(human: human).apply(to: camera)
        return camera
    }
}
