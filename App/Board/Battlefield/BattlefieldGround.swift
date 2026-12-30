import ChessCore
import RealityKit
import UIKit

@MainActor
enum BattlefieldGround {
    static func make(hasScenery: Bool = false) async throws -> Entity {
        let root = Entity()
        root.name = "battlefield-ground"
        var stone = try await material("stone")
        stone.roughness = 0.35
        var light = stone
        light.baseColor.tint = UIColor(red: 0.88, green: 0.84, blue: 0.76, alpha: 1)
        var dark = stone
        dark.baseColor.tint = UIColor(red: 0.20, green: 0.19, blue: 0.20, alpha: 1)
        if hasScenery {
            light.baseColor.tint = UIColor(red: 1.0, green: 0.97, blue: 0.90, alpha: 1)
            light.roughness = 0.80
            dark.baseColor.tint = UIColor(red: 0.58, green: 0.59, blue: 0.63, alpha: 1)
            dark.roughness = 0.92
        }
        let slab = MeshResource.generateBox(size: [0.98, 0.25, 0.98])
        // Full-square hit boxes also cover the narrow joints between slabs.
        let hitBox = ShapeResource.generateBox(size: [1, 0.25, 1])
        for rank in 0..<8 {
            for file in 0..<8 {
                let square = Square(file: file, rank: rank)!
                let tile = ModelEntity(mesh: slab, materials: [(rank + file).isMultiple(of: 2) ? dark : light])
                tile.name = "slab-\(square.algebraic)"
                tile.position = SquareMapping.world(square) + [0, -0.125, 0]
                tile.components.set(InputTargetComponent())
                tile.components.set(CollisionComponent(shapes: [hitBox]))
                root.addChild(tile)
            }
        }
        // The themed dais and terrain surround the same 64 interactive slabs.
        guard !hasScenery else { return root }
        for sign: Float in [-1, 1] {
            let end = ModelEntity(mesh: .generateBox(size: [9.2, 0.25, 0.6]), materials: [light])
            end.position = [0, -0.125, sign * 4.3]
            root.addChild(end)
            let side = ModelEntity(mesh: .generateBox(size: [0.6, 0.25, 8]), materials: [light])
            side.position = [sign * 4.3, -0.125, 0]
            root.addChild(side)
        }

        // Two ground levels: mud around the plaza, grass out to the horizon.
        let mud = try await material("mud", repeats: 22)
        let grass = try await material("grass", repeats: 80)
        let field = ModelEntity(mesh: .generatePlane(width: 160, depth: 160), materials: [grass])
        field.position.y = -0.04
        root.addChild(field)
        let clearing = ModelEntity(mesh: .generatePlane(width: 44, depth: 44), materials: [mud])
        clearing.position.y = -0.03
        root.addChild(clearing)
        return root
    }

    private static func material(_ name: String, repeats: Float = 1) async throws -> PhysicallyBasedMaterial {
        let diffuse = try await texture("\(name)_diff", semantic: .color)
        let normal = try await texture("\(name)_nor", semantic: .normal)
        let roughness = try await texture("\(name)_rough", semantic: .raw)
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: .white, texture: .init(diffuse))
        material.normal = .init(texture: .init(normal))
        material.roughness = .init(texture: .init(roughness))
        material.textureCoordinateTransform = .init(scale: [repeats, repeats])
        return material
    }

    private static func texture(_ name: String, semantic: TextureResource.Semantic) async throws -> TextureResource {
        guard let url = Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "scene") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try await TextureResource(contentsOf: url, options: .init(semantic: semantic))
    }
}
