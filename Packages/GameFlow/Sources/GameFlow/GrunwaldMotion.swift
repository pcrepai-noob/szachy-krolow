import ChessCore
import Foundation
import simd

/// Kept by one board, including quiet moves between captures.
public struct MotionHistory {
    private var lastCapture: Int?
    private var previousWasCapture = false
    private let look: GrunwaldLook
    public init(look: GrunwaldLook = .oversized) { self.look = look }

    public mutating func plan(_ move: Move, before: Position, ply: Int, pace: GamePace,
                              reduced: Bool = false, asset: String = "", attackDuration: Double = 0,
                              forced: Int? = nil, aspect: Float = 1.33) -> GrunwaldMotion {
        let capture = CapturePlan.make(move: move, before: before, fast: pace == .fast)
        var variant = ply % 3 + 1
        if capture != nil, lastCapture == variant { variant = variant % 3 + 1 }
        if let forced, (1...3).contains(forced) { variant = forced }
        let consecutive = previousWasCapture
        previousWasCapture = capture != nil
        if previousWasCapture { lastCapture = variant }
        return GrunwaldMotion(move, before: before, capture: capture, pace: pace, reduced: reduced,
                              variant: variant, consecutive: consecutive, asset: asset,
                              attackDuration: attackDuration, aspect: aspect, look: look)
    }
}

public struct GrunwaldMotion: Sendable {
    public enum Phase: Sendable {
        case approach, turn, prepare, crouch, flight, land, contact, reaction, hold, fade, occupy
    }

    public struct Segment: Sendable {
        public let kind: Phase
        public let start, duration: Double
        public var end: Double { start + duration }
        func progress(_ t: Double) -> Float { Float(min(1, max(0, (t - start) / duration))) }
    }

    public struct Dust: Sendable {
        public let count: Int
        public let lifetime: Double
        public let radius, height, opacity: Float
    }

    public let move: Move
    public let piece: Piece
    public let pace: GamePace
    public let capturedSquare: Square?
    public let victimPiece: Piece?
    public let castlingRook: Move?
    public let variant: Int
    public let reduced, shake, flash: Bool
    public let dust: Dust?
    public let phases: [Segment]
    public let unlock: Double
    public let apex: Float
    public let direction: SIMD3<Float>
    public let origin, destination, stance, victimOrigin: SIMD3<Float>
    public private(set) var shot: Shot?
    let events: [(time: Double, event: MotionEvent)]
    let steps: Int

    // Fore-aft travel of the ankles during a half cycle in the skinned walk.
    static func stepLength(_ piece: Piece) -> Float {
        switch piece.kind {
        case .pawn: 0.60
        case .rook: piece.side == .white ? 0.64 : 0.66
        case .bishop: piece.side == .white ? 0.68 : 0.71
        case .king: 0.71
        case .queen: 0.62
        case .knight: 0.70
        }
    }
    let attackDuration, clipImpact: Double
    let recoil, defenderStep: SIMD3<Float>
    let reach, strikeHeight: Float
    let impact: Impact?
    let fall: Fall?
    let crowd: [Obstacle]
    public let look: GrunwaldLook
    let aspect: Float

    public static func world(_ square: Square) -> SIMD3<Float> {
        [Float(square.file) - 3.5, 0, 3.5 - Float(square.rank)]
    }

    /// The display index follows the committed position before the first frame.
    /// A captured entity stays in the scene only until the fade or an interruption.
    public func place<T>(in pieces: inout [Square: T], promoted: T?) -> (victim: T?, rook: T?) {
        let actor = pieces.removeValue(forKey: move.from)
        let victim = capturedSquare.flatMap { pieces.removeValue(forKey: $0) }
        pieces[move.to] = promoted ?? actor
        var guardPiece: T?
        if let castlingRook {
            guardPiece = pieces.removeValue(forKey: castlingRook.from)
            pieces[castlingRook.to] = guardPiece
        }
        return (victim, guardPiece)
    }

    struct Obstacle: Sendable {
        let center, size: SIMD3<Float>
        let square: Square
        let height: Float
        var radius: Float { max(size.x, size.z) / 2 }
    }

    fileprivate init(_ move: Move, before: Position, capture: CapturePlan?, pace: GamePace, reduced: Bool,
                     variant: Int, consecutive: Bool, asset: String, attackDuration: Double, aspect: Float, look: GrunwaldLook) {
        self.look = look
        let piece = before[move.from]!
        let knight = piece.kind == .knight
        let rook = piece.kind == .rook
        let victim = capture.flatMap { before[$0.capturedSquare] }
        let origin = Self.world(move.from), destination = Self.world(move.to)
        let victimOrigin = capture.map { Self.world($0.capturedSquare) } ?? destination
        let base: Float = look == .oversized ? 0 : OversizedPiece.baseHeight
        let crowd: [Obstacle] = (0..<64).compactMap { i in
            let square = Square(file: i % 8, rank: i / 8)!
            guard square != move.from, square != capture?.capturedSquare, let other = before[square] else { return nil }
            let size = look.size(of: other)
            return Obstacle(center: Self.world(square), size: size, square: square, height: size.y + base)
        }
        self.crowd = crowd
        self.move = move
        self.piece = piece
        self.pace = pace
        self.reduced = reduced
        self.variant = variant
        self.origin = origin
        self.destination = destination
        self.victimOrigin = victimOrigin
        self.aspect = max(0.5, aspect)
        self.attackDuration = attackDuration
        capturedSquare = capture?.capturedSquare
        victimPiece = victim
        if piece.kind == .king, abs(move.to.file - move.from.file) == 2 {
            let short = move.to.file > move.from.file
            castlingRook = Move(from: Square(file: short ? 7 : 0, rank: move.from.rank)!,
                                to: Square(file: short ? 5 : 3, rank: move.from.rank)!)
        } else { castlingRook = nil }

        let line = (victimOrigin - origin) / simd_distance(victimOrigin, origin)
        var stance = victim == nil ? destination : victimOrigin - line
        var strikeHeight: Float = 0
        let arena = look == .oversized
        var impact = arena ? victim.map { Impact(attacker: piece, defender: $0) } : nil
        if knight, let victim {
            // The diagonal point one square short can sit on another piece.
            // Land on the nearest free neighbour and face the defender.
            let neighbors = (-1...1).flatMap { x in (-1...1).compactMap { z -> SIMD3<Float>? in
                guard let sq = Square(file: move.to.file + x, rank: move.to.rank + z), before[sq] == nil else { return nil }
                return Self.world(sq)
            }}
            let choices = neighbors.sorted { simd_distance($0, stance) < simd_distance($1, stance) }
            if let landing = choices.first {
                stance = landing
                // Fit the last part of the flight to the strike. A planted
                // horse cannot slide backwards to make room for its rider.
                if let impact {
                    for square in choices {
                        let spot = victimOrigin + simd_normalize(square - victimOrigin) * max(1, impact.point.x)
                        guard max(abs(spot.x), abs(spot.z)) <= 3.5,
                              !crowd.contains(where: { simd_distance($0.center, spot) < 0.84 }) else { continue }
                        stance = spot
                        break
                    }
                }
            } else {
                // A surrounded defender can only be reached from above.
                stance = destination
                strikeHeight = look.size(of: victim).y + base
                impact = nil
            }
        }
        self.impact = impact
        if let impact, !knight {
            // Approach to weapon range. A long blade must not force a backwards thrust.
            let distance = simd_distance(origin, victimOrigin)
            let range = max(1, impact.point.x)
            stance = distance <= range ? origin : victimOrigin - line * range
        }
        self.strikeHeight = strikeHeight
        self.stance = stance
        let heading = stance == victimOrigin ? line : simd_normalize(victimOrigin - stance)
        direction = heading
        // On adjacent squares the defender can give a little ground during
        // the wind-up. Don't step through the edge or a neighbouring soldier.
        let give = min(0.28, max(0, (impact?.point.x ?? 0) - simd_distance(stance, victimOrigin)))
        let back = victimOrigin + heading * give
        let clear = max(abs(back.x), abs(back.z)) < 3.9 && !crowd.contains { simd_distance($0.center, back) < 0.84 }
        let adjustment = clear ? heading * give : .zero
        defenderStep = adjustment
        fall = arena && !reduced ? victim.map {
            Fall($0, at: victimOrigin + adjustment, direction: heading, crowd: crowd, pace: pace)
        } : nil
        let side = SIMD3<Float>(-heading.z, 0, heading.x)
        let push = heading * (variant == 3 && rook ? 0.12 : 0.15) + side * (variant == 3 && rook ? 0.09 : 0)
        let victimDepth = victim.map { look.size(of: $0).z / 2 } ?? 0
        recoil = strikeHeight > 0 || crowd.contains {
            simd_distance($0.center, victimOrigin + push) < $0.radius + victimDepth
        } ? .zero : push

        // Legacy D measurements in board units, rounded outwards. The mean
        // shield Z peaks at 30/53. T2 pitch and T3 yaw change the edge reach.
        let front: Float
        switch asset {
        case "pavise_pl", "pavise_tk":
            let depths: [Float] = asset == "pavise_pl" ? [0.505, 0.7535, 0.499] : [0.4967, 0.7457, 0.4788]
            front = depths[variant - 1]
        case "knight_pl": front = 0.4424
        case "knight_tk": front = 0.4544
        case "soldier_pl": front = 0.6592
        case "soldier_tk": front = 0.4327
        case "bishop_pl": front = 0.3673
        case "bishop_tk": front = 0.5976
        case "royal_pl": front = 0.9503
        case "royal_tk": front = 0.8793
        case "queen_pl": front = 0.3687
        case "queen_tk": front = 0.4833
        case "king_pl": front = 1.0264
        case "king_tk": front = 1.2447
        default: front = look.size(of: piece).z / 2
        }
        let fraction = asset.contains("pavise_") ? 30.0 / 53 : MotionTiming.impact(asset)
        clipImpact = attackDuration * fraction
        let separation = impact?.point.x ?? (victimDepth + front)
        let extensionDistance = simd_distance(stance, victimOrigin) - separation
        reach = strikeHeight > 0 ? 0 : arena ? max(0, extensionDistance) : extensionDistance

        let path = stance - origin
        let highest = crowd.filter {
            let t = simd_clamp(simd_dot($0.center - origin, path) / max(0.001, simd_length_squared(path)), 0, 1)
            return simd_distance($0.center, origin + t * path) <= 1.01
        }.map(\.height).max() ?? 0
        apex = knight ? max(0.90, max(highest, strikeHeight) + 0.25) : 0
        let pathLength = simd_length(path)
        let legacySteps = rook && victim != nil ? Int(pace.seconds(2, 3, 1)) : 1
        steps = arena ? max(1, Int((pathLength / Self.stepLength(piece)).rounded(.up))) : legacySteps
        let march = arena ? min(1, Double(max(0, pathLength - 2)) / 4) : 0
        flash = !reduced && victim != nil
        shake = flash && pace != .fast && !arena
        dust = !reduced && knight ? Dust(count: Int(pace.seconds(12, 20, 6)),
            lifetime: pace.seconds(0.35, 0.60, 0.20), radius: Float(pace.seconds(0.45, 0.60, 0.35)),
            height: Float(pace.seconds(0.12, 0.18, 0.08)), opacity: Float(pace.seconds(0.20, 0.25, 0.15))) : nil

        var segments = [Segment](), cues = [(Double, MotionEvent)]()
        var time = 0.0
        func add(_ kind: Phase, _ duration: Double, _ event: MotionEvent? = nil) {
            if let event { cues.append((time, event)) }
            segments.append(Segment(kind: kind, start: time, duration: duration))
            time += duration
        }
        if knight {
            add(.crouch, pace.seconds(0.22, 0.40, 0.12))
            add(.flight, pace.seconds(0.62, 1.12, 0.42), .takeoff)
            add(.land, pace.seconds(0.22, 0.45, 0.14), .landing)
        } else if rook, capture != nil {
            let duration = pace.seconds(0.90, 1.86, 0.40) + march * pace.seconds(0.28, 0.80, 0.19)
            for i in 0..<steps { cues.append((Double(i) * duration / Double(steps), .step)) }
            add(.approach, duration)
            add(.prepare, pace.seconds(0.30, 0.45, 0.15))
        } else if let capture {
            // Same stages as the existing capture. Match compresses them together.
            let scale = pace == .match ? 0.5 : 1.0
            // Spend part of a distant capture on the approach. Keep the
            // original contact and fall timing for adjacent strikes.
            let matchExtra = arena ? min(0.80, max(0, Double(pathLength) / 4.65 - 0.30)) : 0
            let extra = pace.seconds(matchExtra, 0.28 * march, 0.14 * march)
            let trim = max(0, extra - 0.34)
            let advance = arena ? pace.seconds(0.32, 0.42, 0.12) : 0
            let approach = capture.approachDuration * scale + extra
            add(.approach, approach, arena && pathLength < 0.1 ? nil : .step)
            add(.turn, capture.turnDuration * scale)
            add(.prepare, capture.impactDelay * scale - trim * 0.35)
            add(.reaction, capture.fallDuration * scale - trim * 0.40, .contact)
            add(.hold, capture.holdDuration * scale - advance * 0.6 - trim * 0.10)
            add(.fade, capture.fadeDuration * scale - advance * 0.4 - trim * 0.15, .fade)
            add(.occupy, capture.advanceDuration * scale + advance, .step)
        } else {
            let full = MovePlan.make(move: move, piece: piece, fast: false).duration
            let duration = pace.seconds(full == 1 ? 0.65 : 1.05, full, 0.25)
            add(.approach, duration + march * pace.seconds(0.52, 0.88, 0.24), .step)
        }
        if (knight || rook), capture != nil {
            add(.contact, pace.seconds(0.12, 0.15, 0.10), .contact)
            add(.reaction, pace.seconds(0.25, 0.30, 0.15))
            add(.fade, pace.seconds(0.45, 0.60, 0.30), .fade)
            add(.occupy, pace.seconds(0.30, 0.50, 0.20), .step)
        }
        phases = segments
        events = cues
        unlock = time
        if capture != nil, !reduced, pace != .fast, !(pace == .match && consecutive) {
            shot = chooseShot()
        }
    }

    func segment(_ kind: Phase) -> Segment? { phases.first { $0.kind == kind } }
}
