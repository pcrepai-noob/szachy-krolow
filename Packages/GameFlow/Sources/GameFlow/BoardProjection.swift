import ChessCore
import simd

/// Presentation only. The flat symbols and the actors share one square.
public enum ArenaFigures: String, CaseIterable, Sendable {
    // Keep the existing saved choice for the combined view.
    case paired = "soft2D", soft3D, badges, models
    public static let initial = Self.paired

    public var modelOpacity: Float { self == .soft3D ? 0.30 : 1 }

    public var baseOpacity: Float {
        switch self {
        case .paired, .soft3D: 1
        case .badges, .models: 0
        }
    }

    public func visible(pitch: Float, closeup: Bool) -> Self {
        closeup || sin(pitch) <= 0.75 ? .models : self
    }
}

/// Positions on the stone in board units, relative to the current player's view.
public struct ArenaPair: Equatable, Sendable {
    public static let defaultModelScale = 0.85
    public static let defaultSymbolWidth = 0.78
    public static let sizeRange = 0.50...1.00
    public let modelScale, modelOpacity: Float
    public let modelOffset, symbolOffset: SIMD3<Float>
    public let symbolWidth, symbolOpacity: Float

    public init(yaw: Float, modelScale: Double = defaultModelScale,
                symbolWidth: Double = defaultSymbolWidth, transparency: Double = 0,
                symbolTransparency: Double = 0) {
        let range = Self.sizeRange
        self.modelScale = Float(min(range.upperBound, max(range.lowerBound, modelScale)))
        modelOpacity = Float(1 - min(1, max(0, transparency)))
        symbolOpacity = Float(1 - min(1, max(0, symbolTransparency)))
        let turn = simd_quatf(angle: yaw, axis: [0, 1, 0])
        modelOffset = turn.act([0.19, 0, -0.15])
        // The widest ink reaches 46% of the texture from its centre. Fit the
        // rotated corners within the bevel even when the camera is diagonal.
        let width = Float(min(range.upperBound, max(range.lowerBound, symbolWidth)))
        let inset = min(0.20, 0.49 - 0.46 * width)
        let reach = (inset + 0.46 * width) * (abs(cos(yaw)) + abs(sin(yaw)))
        let fit = min(1, 0.49 / reach)
        self.symbolWidth = width * fit
        symbolOffset = turn.act([-inset, 0, inset]) * fit
    }

    /// Keep a quiet move in the same lane. A smaller stride needs more steps
    /// over the same board distance. Combat uses the original full-size pose.
    public func moving(_ frame: GrunwaldMotion.Frame) -> GrunwaldMotion.Frame {
        var result = frame
        result.position += modelOffset
        result.foot += modelOffset
        result.rookPosition = frame.rookPosition.map { $0 + modelOffset }
        result.walkCycle = frame.walkCycle.map { $0 / modelScale }
        result.rookCycle = frame.rookCycle.map { $0 / modelScale }
        if let shadow = frame.shadow {
            result.shadow = .init(offset: shadow.offset, opacity: shadow.opacity,
                                  diameter: shadow.diameter * modelScale, softness: shadow.softness)
        }
        return result
    }
}

/// Matches the horizontal field of view of the RealityKit board camera.
public struct BoardProjection {
    let origin: SIMD3<Float>
    let rotation: simd_quatf
    private let half: SIMD2<Float>
    private let focal: Float

    public init(origin: SIMD3<Float>, rotation: simd_quatf, width: Float, height: Float, horizontalFOV: Float) {
        self.origin = origin
        self.rotation = rotation
        half = [width / 2, height / 2]
        focal = width / (2 * tan(horizontalFOV * .pi / 360))
    }

    /// At the zenith a look-at vector loses the player's orientation. Keep yaw explicit.
    public static func rotation(yaw: Float, pitch: Float) -> simd_quatf {
        simd_quatf(angle: yaw, axis: [0, 1, 0]) * simd_quatf(angle: -pitch, axis: [1, 0, 0])
    }

    public func direction(_ screen: SIMD2<Float>) -> SIMD3<Float> {
        let p = screen - half
        return simd_normalize(rotation.act([p.x, -p.y, -focal]))
    }

    public func plane(_ screen: SIMD2<Float>) -> SIMD3<Float>? {
        let ray = direction(screen)
        guard ray.y < -1e-5, origin.y > 0 else { return nil }
        return origin - ray * (origin.y / ray.y)
    }

    public func project(_ world: SIMD3<Float>) -> SIMD2<Float>? {
        let local = rotation.inverse.act(world - origin)
        guard local.z < -1e-4 else { return nil }
        return half + SIMD2(local.x, -local.y) * (focal / -local.z)
    }

    /// The playing view uses the whole tile, regardless of armour or animation bounds.
    public func square(onBoard screen: SIMD2<Float>) -> Square? {
        guard let p = plane(screen), abs(p.x) < 4, abs(p.z) < 4 else { return nil }
        return Square(file: Int(p.x + 4), rank: Int(4 - p.z))
    }

    public func arenaSquare(at screen: SIMD2<Float>, position: Position, targets: Set<Square>,
                            badges: [Badge] = [], figures: ArenaFigures = .models) -> Square? {
        let ground = square(onBoard: screen)
        if overhead || figures.baseOpacity > 0 { return ground }
        // The entire marked destination remains playable, even through our own crown.
        if let ground, targets.contains(ground) { return ground }
        if let badge = badges.first(where: { $0.contains(screen) }) { return badge.square }
        guard let point = plane(screen) else { return nil }
        // Test the ray against a narrow upright core. A lance, cape or shield
        // crossing the file boundary never extends the selectable area.
        let ray = direction(screen)
        let slope = SIMD2(ray.x, ray.z) / ray.y
        // The middle of a tile competes with the projected body. Keeping it
        // as a candidate also allows a precise tap on the feet in a crowd.
        var nearest = ground.map { simd_distance(point, GrunwaldMotion.world($0)) } ?? .infinity
        var hit = ground
        for index in 0..<64 {
            let square = Square(file: index % 8, rank: index / 8)!
            guard let piece = position[square] else { continue }
            let center = GrunwaldMotion.world(square)
            let delta = SIMD2(point.x - center.x, point.z - center.z)
            let height = OversizedPiece.size(piece.kind, side: piece.side).y
            let y = simd_clamp(-simd_dot(delta, slope) / max(simd_length_squared(slope), 0.0001),
                               height * 0.38, height * 0.94)
            var miss = simd_length(delta + slope * y)
            if piece.kind == .bishop {
                // With the longer lens the idle head can project right over the next tile's centre.
                let head: SIMD3<Float> = piece.side == .white ? [-0.020, 1.579, -0.067] : [0.031, 1.630, 0.025]
                miss = min(miss, simd_length(delta + slope * head.y - SIMD2(head.x, head.z)))
            } else if piece.kind == .knight {
                // The rider and horse have separate silhouettes, especially
                // when the nose extends into the next rank.
                let white = piece.side == .white
                let turn = OversizedPiece.knightRest(at: square, side: piece.side)
                let muzzle: SIMD3<Float> = white ? [0.103, 1.21, 0.861] : [0.088, 1.194, 0.736]
                let helmet: SIMD3<Float> = white ? [-0.077, 1.873, 0.181] : [-0.13, 1.895, 0.297]
                for head in [turn.act(muzzle), turn.act(helmet)] {
                    let distance = simd_length(delta + slope * head.y - SIMD2(head.x, head.z))
                    if distance < 0.18 { miss = min(miss, distance) }
                }
            }
            if miss < 0.31, miss < nearest {
                nearest = miss
                hit = square
            }
        }
        return hit
    }

    public var overhead: Bool { rotation.act([0, 0, 1]).y > 0.999 }

    public struct Badge {
        public let square: Square
        public let piece: Piece
        public let center: SIMD2<Float>
        public let diameter: Float

        public func contains(_ point: SIMD2<Float>) -> Bool {
            simd_distance(point, center) <= diameter / 2
        }
    }

    /// Project the base of each stationary piece. Keep the signs upright and within
    /// their tiles even when the player rotates the board. Omit low panoramas.
    public func badges(in position: Position, movingFrom before: Position? = nil) -> [Badge] {
        let back = rotation.act([0, 0, 1])
        guard back.y > 0.75 else { return [] }
        let right = rotation.act([1, 0, 0])
        // Move up the same tile as the camera tilts so pawn labels clear the crowns behind them.
        let down = SIMD3(-right.z, 0, right.x)
        let vertical = 0.20 - min(0.38, simd_length(SIMD2(back.x, back.z)) * 0.74)
        let inset = (right * 0.20 + down * vertical) / (abs(right.x) + abs(right.z))
        return (0..<64).compactMap { index in
            let square = Square(file: index % 8, rank: index / 8)!
            guard let piece = position[square], before == nil || before?[square] == piece else { return nil }
            let anchor = GrunwaldMotion.world(square) + inset
            guard let center = project(anchor) else { return nil }
            let scale = focal / simd_dot(origin - anchor, back)
            let diameter = min(36, scale * back.y * 0.53)
            guard diameter >= 14, center.x >= diameter / 2, center.x <= half.x * 2 - diameter / 2,
                  center.y >= diameter / 2, center.y <= half.y * 2 - diameter / 2 else { return nil }
            return Badge(square: square, piece: piece, center: center, diameter: diameter)
        }
    }

    /// The central area always belongs to its square, even behind a tall neighbour.
    public static func centralSquare(_ p: SIMD3<Float>) -> Square? {
        guard abs(p.x) < 4, abs(p.z) < 4 else { return nil }
        let file = Int(p.x + 4), rank = Int(4 - p.z)
        guard abs(p.x - Float(file) + 3.5) <= 0.32, abs(p.z + Float(rank) - 3.5) <= 0.32 else { return nil }
        return Square(file: file, rank: rank)
    }
}

public enum GrunwaldLook: String, CaseIterable, Sendable {
    // The full-size preset is also used by the local and online duel layout.
    case original = "A", clear = "B", silhouette = "C", legacyD = "D", oversized = "Arena"
    // Older builds stored A–D. A saved comparison must never replace Arena.
    public static func forChapter(_ id: String?, selection _: String? = nil) -> Self {
        switch id {
        case "cedynia-972", "niemcza-1017", "krakow-1345", "grunwald-1410", "orsza-1514", "wieden-1683":
            .oversized
        default: .original
        }
    }

    public var usesBoardLens: Bool { self == .oversized || self == .legacyD }

    func size(of piece: Piece) -> SIMD3<Float> {
        self == .oversized ? OversizedPiece.size(piece.kind, side: piece.side)
                           : OversizedPiece.legacySize(piece.kind, side: piece.side)
    }

    private var framing: (pitch: Float, fov: Float, ahead: Float) {
        switch self {
        // Keep D's tilt. A longer lens brings the far rank closer to the near rank's width.
        case .oversized: (1.03, 5.16, 0.60)
        case .legacyD: (1.03, 18.85, 0.60)
        case .original: (1.12, 23.8, 0.18)
        case .clear, .silhouette: (1.18, 18.6, 0.18)
        }
    }

    public var pitch: Float { framing.pitch }
    public var distance: Float { self == .oversized ? 96 : self == .original ? 23 : 28 }
    public var orbitDistance: Float { usesBoardLens ? 23 : distance }
    public var fov: Float { framing.fov }
    public static let panoramaPitch: Float = 0.38

    public func initialFocus(yaw: Float) -> SIMD3<Float> {
        [-sin(yaw) * framing.ahead, 0, -cos(yaw) * framing.ahead]
    }

    public func startingView(yaw: Float, angled: Bool = false) -> (pitch: Float, focus: SIMD3<Float>) {
        if self == .oversized && !angled { return (.pi / 2, .zero) }
        return (pitch, initialFocus(yaw: yaw))
    }

    // Keep pinch distances in the original range. Interpolate the span at the focus
    // and the physical distance together so the board does not shrink mid-transition.
    public func lens(orbit: Float, pitch angle: Float, yaw: Float, position _: Position? = nil)
        -> (distance: Float, fov: Float, board: Float, offsetX: Float) {
        let near = max(0, 1 - orbit / 23)
        let wide: Float = usesBoardLens ? 23.8 : fov
        let free = wide + (49.8 - wide) * near * near
        guard usesBoardLens else { return (orbit, free, 0, 0) }
        let tilt = self == .oversized ? max(0, pitch - angle) : abs(pitch - angle)
        let departure = max(abs(sin(yaw)) / 0.62, tilt / (pitch - Self.panoramaPitch))
        let t = min(1, max(departure, abs(orbit - orbitDistance) / 11))
        let board = 1 - t * t * (3 - 2 * t)
        let ratio = distance / orbitDistance
        let scale = 1 + (ratio - 1) * board
        let tight = tan(fov * .pi / 360) * ratio
        let span = tight * board + tan(free * .pi / 360) * (1 - board)
        // The large pavise projects further left than right. Keep the same
        // margin throughout the match and ease it out during free orbit.
        let tiltWeight = min(1, max(0, (.pi / 2 - angle) / (.pi / 2 - pitch)))
        let shift = self == .oversized ? -0.01 * cos(yaw) * board * tiltWeight : 0
        return (orbit * scale, atan(span / scale) * 360 / .pi, board, shift)
    }
}

#if DEBUG || os(macOS)
public struct RecognitionAttempt {
    public let look: GrunwaldLook
    public let target: Piece
    public let rank: Int
    public let answer: Piece
    public var correct: Bool { target == answer }
    public init(look: GrunwaldLook, target: Piece, rank: Int, answer: Piece) {
        self.look = look
        self.target = target
        self.rank = rank
        self.answer = answer
    }
}

public enum TrialPositions {
    public static let fixed: [Position] = [
        .start,
        Position(fen: "2kr1b1r/pp1n1ppp/2p1pn2/q7/2BP2b1/2N2N2/PPPBQPPP/2KR3R w - - 4 10")!,
        Position(fen: "r2q1rk1/pb1n1ppp/1p3n2/2pp2B1/3P4/P1QBPP2/1P2N1PP/R3K2R b KQ - 1 12")!
    ]

    public static func unseen() -> Position {
        var game = Game()
        for _ in 0..<Int.random(in: 12...30) {
            let position = game.position
            let quiet = position.legalMoves().filter {
                !BoardLayout.isCapture(from: $0.from, to: $0.to, position: position) && $0.promotion == nil
            }
            guard let move = quiet.randomElement() else { break }
            var next = game
            guard (try? next.play(move)) != nil, next.status == .ongoing else { break }
            game = next
        }
        return game.position
    }
}
#endif
