import ChessCore
import simd

extension GrunwaldMotion {
    // First surface intersection along +Z in the skinned attack and idle poses
    // above 0.26 squares, excluding incidental contact at the feet or hem.
    // Each row gives separation, lateral offset, height and reach from the attacker.
    struct Impact: Sendable {
        let offset: SIMD3<Float>
        let point: SIMD4<Float>

        init(attacker: Piece, defender: Piece) {
            let index: Int = switch defender.kind {
            case .pawn: 0
            case .rook: 1
            case .knight: 2
            case .bishop: 3
            case .queen, .king: 4
            }
            let contacts: [SIMD4<Float>]
            switch (attacker.kind, attacker.side) {
            case (.rook, .white):
                offset = [0, 0, 0]
                contacts = [[1.053, 0.09, 0.82, 0.58], [1.077, -0.17, 1.42, 0.583],
                            [1.425, -0.08, 0.99, 0.571], [1.234, 0.13, 1.01, 0.587], [0.84, -0.06, 1.2, 0.566]]
            case (.pawn, .white):
                offset = [0.26, -0.0684, 0]
                contacts = [[1.556, 0.11, 0.99, 1.161], [1.634, 0.01, 1.02, 1.166],
                            [1.965, -0.09, 1.03, 1.123], [1.801, 0.12, 1.0, 1.161], [1.316, 0.07, 1.0, 1.169]]
            case (.queen, .white):
                offset = [0.12, 0, 0]
                contacts = [[1.211, 0.02, 1.28, 1.003], [1.476, 0.02, 1.28, 1.003],
                            [1.714, -0.04, 1.31, 0.949], [1.111, 0.01, 1.28, 1.005], [1.137, 0.01, 1.28, 1.005]]
            case (.king, .white):
                offset = [-0.13, 0.0111, 0]
                contacts = [[1.604, 0.09, 1.37, 1.373], [1.838, -0.03, 1.47, 1.36],
                            [1.889, -0.15, 1.34, 1.141], [1.923, 0.16, 1.33, 1.314], [1.579, -0.02, 1.46, 1.358]]
            case (.bishop, .white):
                offset = [0.275, -0.0075, 0]
                contacts = [[0.813, -0.04, 0.95, 0.459], [0.931, -0.04, 0.97, 0.462],
                            [1.274, -0.1, 1.0, 0.413], [0.643, -0.04, 0.95, 0.459], [0.63, 0.29, 0.83, 0.321]]
            case (.knight, .white):
                offset = [0, 0.0684, 0]
                contacts = [[1.357, 0.14, 1.02, 0.971], [1.437, 0.1, 1.12, 1.001],
                            [1.58, 0, 1.18, 0.834], [1.606, 0.13, 1.01, 0.959], [1.129, 0.18, 1.11, 1.004]]
            case (.rook, .black):
                offset = [0, 0, 0]
                contacts = [[1.288, 0.1, 0.84, 0.71], [1.085, 0.05, 1.35, 0.723],
                            [1.676, -0.13, 1.11, 0.681], [0.982, -0.05, 0.54, 0.645], [0.969, -0.06, 1.2, 0.695]]
            case (.pawn, .black):
                offset = [0, -0.0639, 0]
                contacts = [[1.056, -0.06, 0.38, 0.702], [1.023, 0.01, 0.32, 0.722],
                            [1.418, -0.13, 1.12, 0.428], [0.974, -0.09, 0.39, 0.689], [1.002, 0.01, 0.32, 0.722]]
            case (.queen, .black):
                offset = [0.12, 0, 0]
                contacts = [[1.189, 0.02, 1.28, 1.003], [1.344, 0.01, 1.28, 1.005],
                            [1.873, -0.06, 1.31, 0.954], [1.06, 0.01, 1.28, 1.005], [1.137, 0.01, 1.28, 1.005]]
            case (.king, .black):
                offset = [-0.13, 0.0637, 0]
                contacts = [[1.613, 0.13, 1.44, 1.353], [1.705, 0.08, 1.42, 1.368],
                            [1.981, -0.17, 1.45, 1.169], [1.352, 0.1, 1.43, 1.375], [1.582, 0.08, 1.42, 1.368]]
            case (.bishop, .black):
                offset = [0.15, -0.0184, 0]
                contacts = [[1.158, 0.06, 1.39, 0.92], [1.335, -0.04, 1.5, 0.987],
                            [1.859, -0.01, 1.49, 0.984], [1.029, -0.02, 1.53, 0.961], [1.194, 0.03, 1.46, 0.972]]
            case (.knight, .black):
                offset = [0, 0.0641, 0]
                contacts = [[1.373, 0.1, 0.88, 0.827], [1.192, 0.1, 1.05, 0.879],
                            [1.581, 0.02, 1.2, 0.799], [0.931, 0.08, 0.89, 0.821], [1.036, 0.03, 1.21, 0.802]]
            }
            point = contacts[index]
        }
    }
}

extension GrunwaldMotion {
    struct Fall: Sendable {
        let start, end: Float
        let offset: SIMD3<Float>
        let yaw: Float
        let push: SIMD3<Float>
        let confined: Bool

        init(_ victim: Piece, at origin: SIMD3<Float>, direction: SIMD3<Float>,
             crowd: [Obstacle], pace: GamePace) {
            // Moving part of death, ending on the ground before the weapon drifts.
            // Recenter clips authored with a different hip origin from idle.
            let white = victim.side == .white
            switch victim.kind {
            case .pawn:
                (start, end) = white ? (0.16, 0.72) : (0.38, 0.83)
                offset = white ? [0.46, 0.06, 0.09] : [0.37, 0.05, 0.08]
            case .rook:
                (start, end) = (0.16, 0.80)
                offset = .zero
            case .knight:
                (start, end) = (0.27, 0.87)
                offset = [0, white ? 0.36 : 0.30, 0]
            case .queen:
                (start, end) = (0.12, 1.0)
                offset = .zero
            case .bishop, .king:
                (start, end) = (0.43, 0.81)
                offset = [0.02, 0.11, 0]
            }

            // Sweep a body-width corridor. Prefer falling away from the blow,
            // then sideways along a clear file. Horses roll onto their left flank.
            let length = OversizedPiece.size(victim.kind, side: victim.side).y
            var best = -Float.infinity
            var angle: Float = 0
            var axis = direction
            for i in -6...6 {
                let turn = Float(i) * .pi / 12
                let ray = simd_quatf(angle: turn, axis: [0, 1, 0]).act(direction)
                let head = origin + ray * length
                var gap = min(0.25, 4.1 - max(abs(head.x), abs(head.z)))
                for other in crowd {
                    let delta = other.center - origin
                    let along = simd_clamp(simd_dot(delta, ray), 0, length)
                    gap = min(gap, simd_length(delta - ray * along) - min(0.55, other.radius) - 0.36)
                }
                let score = min(gap, 0.06) - abs(turn) * 0.025
                if score > best {
                    angle = turn
                    axis = ray
                    best = score
                }
            }
            yaw = angle - (victim.kind == .knight ? .pi / 2 : 0)
            confined = best < -0.05
            push = confined ? .zero : axis * Float(pace.seconds(0.20, 0.24, 0.15))
        }
    }

    // Horizontal offset of the walk loop relative to the idle feet and its sole height.
    var walkOffset: SIMD3<Float> {
        let white = piece.side == .white
        switch piece.kind {
        case .pawn: return white ? [0.31, -0.085, 0.10] : [0.32, -0.075, 0.10]
        case .queen: return .zero
        case .king: return [0, white ? -0.046 : -0.034, 0]
        case .bishop: return [0, white ? -0.033 : -0.048, 0]
        case .knight, .rook: return .zero
        }
    }
}
