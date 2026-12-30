import ChessCore
import Foundation
import GameFlow
import RealityKit

@MainActor
final class BattlefieldModels {
    static let shared = BattlefieldModels()
    private var templates: [String: Entity] = [:]
    private var unavailable: Set<String> = []

    private var activePrefix: String?
    func prepare(prefix: String) {
        guard activePrefix != prefix else { return }
        activePrefix = prefix
        templates.removeAll()
        unavailable.removeAll()
        PieceClips.resetCache()
    }

    static func asset(for kind: PieceKind, side: Side) -> String {
        let army = BattlefieldArmy.forSide(side).rawValue
        switch kind {
        case .king: return "king_\(army)"
        case .queen: return "royal_\(army)"
        case .bishop: return "bishop_\(army)"
        case .knight: return "knight_\(army)"
        case .pawn: return "soldier_\(army)"
        case .rook: return "pavise_\(army)"
        }
    }

    static func usesArenaClips(_ name: String) -> Bool {
        name.hasPrefix("royal_") || name.hasPrefix("charger_")
    }

    /// Background-army soldier: a light version of the pawn (about 3k faces, small textures);
    /// the soldiers round the board are only ever seen from a distance.
    func soldier(side: Side, prefix: String = "") async -> Entity? {
        await figure(named: prefix + "soldier_far_\(BattlefieldArmy.forSide(side).rawValue)", height: 1.05)
    }

    func figure(named name: String, height: Float, placement: OversizedPiece? = nil) async -> Entity? {
        guard let source = await template(named: name) else { return nil }
        let model = source.clone(recursive: true)
        let root = Entity()
        root.name = name
        let normalized = Entity()
        normalized.addChild(model)
        root.addChild(normalized)
        if let placement {
            normalized.scale = placement.scale
            normalized.position = placement.translation
            return root
        }
        let bounds = model.visualBounds(relativeTo: normalized)
        guard bounds.extents.y.isFinite, bounds.extents.y > 0 else { return nil }
        // Keep normalization outside the animated USDZ hierarchy.
        let scale = height / bounds.extents.y
        normalized.scale = SIMD3(repeating: scale)
        normalized.position = [-bounds.center.x * scale, -bounds.min.y * scale, -bounds.center.z * scale]
        return root
    }

    private func template(named name: String) async -> Entity? {
        if let cached = templates[name] { return cached }
        guard !unavailable.contains(name) else { return nil }
        let arena = Self.usesArenaClips(name) ||
            (activePrefix == "GrunwaldArena" && (name.hasPrefix("king_") || name.hasPrefix("pavise_")))
        // Release unpacks figures next to one copy of their shared textures.
        let folder = arena ? "GrunwaldArena" : "pieces"
        var file = Bundle.main.url(forResource: name, withExtension: "usdz", subdirectory: folder)
            ?? Bundle.main.url(forResource: name, withExtension: "usdc", subdirectory: folder)
        if activePrefix == "GrunwaldD", !name.hasPrefix("soldier_far_"),
           let oversized = Bundle.main.url(forResource: name, withExtension: "usdz", subdirectory: "GrunwaldD") {
            file = oversized
        }
        #if DEBUG
        if activePrefix == "GrunwaldC", let alternate = Bundle.main.url(
            forResource: name, withExtension: "usdz", subdirectory: "GrunwaldC") {
            file = alternate
        }
        #endif
        guard let url = file,
              let model = try? await Entity(contentsOf: url) else {
            unavailable.insert(name)
            #if DEBUG
            print("Battlefield: \(name).usdz unavailable; using fallback")
            #endif
            return nil
        }
        drawBothSides(model)
        templates[name] = model
        #if DEBUG
        logJoints(in: model, asset: name)
        #endif
        return model
    }

    /// Generated capes are two layers (cloth and lining) and decimation tears holes in the outer one
    /// whose edges fuse with the lining, so they cannot be patched. Drawing back faces too shows the
    /// lining through a tear instead of seeing straight through the figure.
    static let lookEnabled: Bool = {
        #if DEBUG
        return !ProcessInfo.processInfo.arguments.contains("-classicLook")
        #else
        return true
        #endif
    }()

    private func drawBothSides(_ entity: Entity) {
        if var component = entity.components[ModelComponent.self] {
            component.materials = component.materials.map { material in
                guard var pbr = material as? PhysicallyBasedMaterial else {
                    #if DEBUG
                    print("Battlefield: non-PBR material \(type(of: material)) stays single-sided")
                    #endif
                    return material
                }
                pbr.faceCulling = .none
                if Self.lookEnabled {
                    // Keep the ORM channels. The previous min(1, max(x, 1) * 1.4)
                    // was always 1. Scaling the map cannot raise very dark texels.
                    if pbr.roughness.texture == nil {
                        pbr.roughness.scale = max(0.52, pbr.roughness.scale)
                    }
                    pbr.metallic.scale *= 0.73
                    pbr.specular = .init(floatLiteral: 0.31)
                }
                return pbr
            }
            entity.components.set(component)
        }
        for child in entity.children { drawBothSides(child) }
    }

    #if DEBUG
    private func logJoints(in entity: Entity, asset: String) {
        if let model = entity as? ModelEntity, !model.jointNames.isEmpty {
            print("Battlefield \(asset) jointNames=\(model.jointNames)")
        }
        for child in entity.children { logJoints(in: child, asset: asset) }
    }
    #endif
}
