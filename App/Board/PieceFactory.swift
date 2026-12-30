import ChessCore
import RealityKit
import UIKit

protocol PieceEntityFactory {
    @MainActor func entity(for piece: Piece) async -> Entity
}

struct PrimitivePieceFactory: PieceEntityFactory {
    @MainActor
    func entity(for piece: Piece) async -> Entity {
        let root = Entity()
        let body = SimpleMaterial(
            color: piece.side == .white
                ? UIColor(red: 232/255, green: 220/255, blue: 192/255, alpha: 1)
                : UIColor(red: 27/255, green: 20/255, blue: 16/255, alpha: 1),
            roughness: 0.35, isMetallic: false
        )
        let trim = SimpleMaterial(
            color: piece.side == .white
                ? UIColor(red: 0.70, green: 0.55, blue: 0.27, alpha: 1)
                : UIColor(red: 0.73, green: 0.77, blue: 0.80, alpha: 1),
            roughness: 0.3, isMetallic: true
        )
        func add(_ mesh: MeshResource, at position: SIMD3<Float>, accent: Bool = false) -> ModelEntity {
            let part = ModelEntity(mesh: mesh, materials: [accent ? trim : body])
            part.position = position
            root.addChild(part)
            return part
        }
        @discardableResult
        func cylinder(_ height: Float, _ radius: Float, _ y: Float, accent: Bool = false) -> ModelEntity {
            add(.generateCylinder(height: height, radius: radius), at: [0, y, 0], accent: accent)
        }
        _ = cylinder(0.12, 0.34, 0.06)
        _ = cylinder(0.04, 0.30, 0.14, accent: true)
        let height: Float
        switch piece.kind {
        case .pawn:
            _ = add(.generateCone(height: 0.48, radius: 0.23), at: [0, 0.40, 0])
            height = 0.64
        case .rook:
            _ = cylinder(0.46, 0.23, 0.39)
            _ = cylinder(0.12, 0.29, 0.66)
            for x: Float in [-0.20, 0.20] {
                for z: Float in [-0.20, 0.20] {
                    _ = add(.generateBox(size: [0.16, 0.17, 0.16]), at: [x, 0.78, z])
                }
            }
            height = 0.87
        case .bishop:
            _ = add(.generateCone(height: 0.67, radius: 0.24), at: [0, 0.49, 0])
            _ = add(.generateSphere(radius: 0.13), at: [0, 0.87, 0])
            height = 1.0
        case .knight:
            _ = cylinder(0.20, 0.23, 0.26)
            let wedge = add(knightMesh(), at: [0, 0.65, 0])
            wedge.orientation = simd_quatf(angle: -.pi / 9, axis: [1, 0, 0])
            height = 1.04
        case .queen:
            _ = cylinder(0.68, 0.19, 0.50)
            _ = cylinder(0.07, 0.27, 0.85, accent: true)
            _ = add(.generateSphere(radius: 0.17), at: [0, 1.03, 0])
            height = 1.20
        case .king:
            _ = cylinder(0.80, 0.21, 0.56)
            _ = cylinder(0.07, 0.27, 0.99, accent: true)
            _ = add(.generateBox(size: [0.10, 0.43, 0.10]), at: [0, 1.25, 0])
            _ = add(.generateBox(size: [0.36, 0.10, 0.10]), at: [0, 1.30, 0])
            height = 1.47
        }
        root.orientation = simd_quatf(angle: piece.side == .white ? 0 : .pi, axis: [0, 1, 0])
        root.components.set(InputTargetComponent())
        root.components.set(CollisionComponent(shapes: [
            .generateBox(width: 0.72, height: height, depth: 0.72)
                .offsetBy(translation: [0, height / 2, 0])
        ]))
        return root
    }

    @MainActor
    private func knightMesh() -> MeshResource {
        var mesh = MeshDescriptor(name: "knight")
        mesh.positions = MeshBuffers.Positions([
            [-0.20, -0.30, 0.16], [0.20, -0.30, 0.16], [-0.12, 0.32, 0.16],
            [-0.20, -0.30, -0.16], [0.20, -0.30, -0.16], [-0.12, 0.32, -0.16]
        ])
        mesh.primitives = .triangles([
            0, 1, 2, 5, 4, 3, 0, 3, 4, 0, 4, 1,
            1, 4, 5, 1, 5, 2, 2, 5, 3, 2, 3, 0
        ])
        // Fixed, closed triangular prism; all indices refer to the six vertices above.
        return try! MeshResource.generate(from: [mesh])
    }
}
