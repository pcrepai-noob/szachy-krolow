import ChessCore
import GameFlow
import RealityKit
import UIKit

struct LivingPieceFactory: PieceEntityFactory {
    var prefix = ""
    var look: GrunwaldLook = .original
    var measurements: [String: OversizedPiece.Measurements] = [:]
    @MainActor
    func entity(for piece: Piece) async -> Entity {
        var height: Float
        switch piece.kind {
        case .pawn: height = 0.94
        case .rook: height = 1.42
        case .knight: height = 1.48
        case .bishop: height = 1.28
        case .queen: height = 1.32
        case .king: height = 1.48
        }
        var width: Float = 1, depth: Float = 1
        if look == .silhouette {
            switch piece.kind {
            case .pawn: (height, width, depth) = (0.83, 0.95, 0.94)
            case .rook: (height, width, depth) = (1.39, 1, 1.08)
            case .knight: (height, width, depth) = (1.32, 1.16, 0.86)
            case .bishop: (height, width, depth) = (1.46, 0.89, 0.94)
            case .queen: (height, width, depth) = (1.48, 1.17, 1.02)
            case .king: (height, width, depth) = (1.66, 1, 0.96)
            }
        }
        let asset = BattlefieldModels.asset(for: piece.kind, side: piece.side)
        let placement = look == .oversized
            ? OversizedPiece(piece.kind, side: piece.side, measured: measurements[asset]) : nil
        if let placement { height = placement.size.y }
        if look == .legacyD { height = OversizedPiece.legacySize(piece.kind, side: piece.side).y }
        let name: String
        if piece.kind == .queen {
            name = asset
        } else if piece.kind == .knight, look == .oversized, prefix.isEmpty {
            name = "charger_" + BattlefieldArmy.forSide(piece.side).rawValue
        } else {
            name = prefix + asset
        }
        var loaded = await BattlefieldModels.shared.figure(named: name, height: height, placement: placement)
        // Keep the previous models available if a device cannot load a new asset.
        if loaded == nil, piece.kind == .rook {
            height = 1.30
            let army = BattlefieldArmy.forSide(piece.side).rawValue
            loaded = await BattlefieldModels.shared.figure(named: "guard_\(army)", height: height)
            if loaded == nil {
                loaded = await BattlefieldModels.shared.figure(named: "rook_\(army)", height: height)
            }
        }
        guard let root = loaded else {
            return await PrimitivePieceFactory().entity(for: piece)
        }
        if look == .legacyD, let body = root.children.first {
            let size = OversizedPiece.legacySize(piece.kind, side: piece.side)
            let extent = body.visualBounds(relativeTo: root).extents
            let fit = SIMD3<Float>(size.x / max(0.001, extent.x), 1, size.z / max(0.001, extent.z))
            body.scale *= fit
            body.position *= fit
            body.position.y += OversizedPiece.baseHeight
            root.addChild(Self.plinth(for: piece))
        } else if look == .silhouette, let body = root.children.first {
            let extent = body.visualBounds(relativeTo: root).extents
            let x = min(width, 0.94 / max(0.001, extent.x))
            let z = min(depth, 0.94 / max(0.001, extent.z))
            body.scale *= [x, 1, z]
            body.position *= [x, 1, z]
        }
        // USDZ faces +Z; white's opponents are toward -Z (SquareMapping).
        root.orientation = simd_quatf(angle: piece.side == .white ? .pi : 0, axis: [0, 1, 0])
        root.components.set(InputTargetComponent())
        root.components.set(CollisionComponent(shapes: [
            .generateBox(width: 0.72, height: height, depth: 0.72)
                .offsetBy(translation: [0, height / 2, 0])
        ]))
        return root
    }

    // Append after the model. Animation playback looks up the first child.
    @MainActor private static let rim = MeshResource.generateCylinder(height: 0.013, radius: 0.5)
    @MainActor private static let top = MeshResource.generateCylinder(height: 0.021, radius: 0.463)

    @MainActor
    private static func plinth(for piece: Piece) -> Entity {
        let gold = piece.side == .white
        var metal = PhysicallyBasedMaterial()
        metal.baseColor.tint = gold ? UIColor(red: 0.57, green: 0.43, blue: 0.21, alpha: 1)
                                    : UIColor(red: 0.28, green: 0.31, blue: 0.35, alpha: 1)
        metal.metallic = 0.74
        metal.roughness = 0.49
        var patina = metal
        patina.baseColor.tint = gold ? UIColor(red: 0.36, green: 0.31, blue: 0.17, alpha: 1)
                                     : UIColor(red: 0.15, green: 0.17, blue: 0.21, alpha: 1)
        patina.roughness = 0.63
        let base = ModelEntity(mesh: rim, materials: [metal])
        base.name = "GrunwaldD-base"
        base.position.y = 0.0075
        let face = ModelEntity(mesh: top, materials: [patina])
        face.position.y = 0.017
        base.addChild(face)
        let diameter: Float = switch piece.kind {
        case .pawn: 0.50
        case .bishop: 0.60
        case .rook: 0.79
        case .knight: 0.70
        case .queen, .king: 0.74
        }
        base.scale = [diameter, 1, piece.kind == .knight ? 0.82 : diameter]
        return base
    }

    @MainActor
    private func applyEbony(to entity: Entity, silverTrim: Bool) {
        let ebony = UIColor(red: 42/255, green: 32/255, blue: 24/255, alpha: 1)
        let silver = UIColor(red: 0.73, green: 0.77, blue: 0.80, alpha: 1)
        if var model = entity.components[ModelComponent.self] {
            model.materials = model.materials.map { original in
                if var material = original as? SimpleMaterial {
                    if silverTrim, case .float(let metallic) = material.metallic, metallic > 0.5 {
                        material.color.tint = silver
                    } else { material.color.tint = ebony }
                    material.roughness = 0.3
                    return material
                }
                var material = original as? PhysicallyBasedMaterial ?? PhysicallyBasedMaterial()
                let metalTrim = silverTrim && material.metallic.texture == nil && material.metallic.scale > 0.5
                material.baseColor.tint = metalTrim ? silver : ebony
                material.roughness = 0.3
                return material
            }
            entity.components.set(model)
        }
        for child in entity.children { applyEbony(to: child, silverTrim: silverTrim) }
    }
}
