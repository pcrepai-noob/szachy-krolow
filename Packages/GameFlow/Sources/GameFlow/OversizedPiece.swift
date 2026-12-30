import ChessCore
import simd

/// One transform outside the animated hierarchy. Measurements are in USD world
/// space after skinning the first idle frame, including the weapon and the kings’ crowns.
public struct OversizedPiece: Sendable {
    public static let baseHeight: Float = 0.035 // Legacy D only
    public static let castlingFrame: Float = 1.33

    public let scale: SIMD3<Float>
    public let translation: SIMD3<Float>
    public let size: SIMD3<Float>

    public struct Measurements: Codable, Sendable {
        public let span, soles: SIMD3<Float>
    }

    public init(_ role: PieceKind, side: Side, measured: Measurements? = nil) {
        let span, soles: SIMD3<Float>
        let height: Float
        let white = side == .white
        switch role {
        case .pawn:
            height = 0.94 * 1.55
            span = white ? [0.4663093, 0.8183718, 0.5531843] : [0.3554057, 0.8245931, 0.5491166]
            soles = white ? [0.2159626, 0.4847020, 0.0004721] : [0.1683491, 0.4786689, 0.0094451]
        case .rook:
            height = 1.42 * 1.22
            span = white ? [0.5725369, 0.8567793, 0.3980684] : [0.5833022, 0.8955945, 0.4508943]
            soles = white ? [0.0011402, 0.5007576, 0.0701399] : [-0.0069169, 0.5074949, 0.0203740]
        case .knight:
            height = 1.48 * 1.38
            span = white ? [0.2609177, 0.6369659, 0.5611144] : [0.2193086, 0.6352090, 0.4658695]
            soles = white ? [-0.0032776, 0.6500000, -0.0315319] : [-0.0075609, 0.6499998, -0.0651484]
        case .bishop:
            height = 1.28 * 1.55
            span = white ? [0.3636738, 0.8224774, 0.3611169] : [0.3459482, 0.8286596, 0.4475597]
            soles = white ? [-0.0055693, 0.4775176, -0.0148167] : [-0.0154163, 0.4713808, 0.0441694]
        case .queen:
            height = 1.32 * 1.55
            span = [1.0469989, 1.8721818, 0.9799751]
            soles = [0, -0.0008183, 0]
        case .king:
            height = 1.48 * 1.50
            span = white ? [0.3930551, 0.9441146, 0.4665030] : [0.4461533, 0.9349753, 0.4085531]
            soles = white ? [-0.0111571, 0.4735099, 0.0267237] : [-0.0056695, 0.4686767, 0.0086991]
        }
        let bounds = measured?.span ?? span
        scale = SIMD3(repeating: height / bounds.y)
        translation = -(measured?.soles ?? soles) * scale
        size = bounds * scale
    }

    /// Turn the horse into the gap between pawns. A narrower angle keeps
    /// the tail in frame on the outer files.
    public static func knightRest(at square: Square, side: Side) -> simd_quatf {
        let angle: Float = square.file == 0 || square.file == 7 ? 0.48 : 0.62
        let inward = square.file < 4 ? angle : -angle
        return simd_quatf(angle: side == .white ? .pi - inward : inward, axis: [0, 1, 0])
    }

    public static func size(_ role: PieceKind, side: Side = .white) -> SIMD3<Float> {
        Self(role, side: side).size
    }

    public static func legacySize(_ role: PieceKind, side: Side = .white) -> SIMD3<Float> {
        switch role {
        case .pawn: [0.6, 1.03, 0.599]
        case .rook: [0.987, 1.49, 0.99]
        case .knight: [0.895, 1.46, 0.862]
        case .bishop: [0.763, 1.51, 0.743]
        case .queen: side == .white ? [0.98, 1.58, 0.977] : [0.97, 1.55, 0.904]
        case .king: [0.982, 1.72, 0.984]
        }
    }
}
