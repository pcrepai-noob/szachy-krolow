import ChessCore
import Foundation

public struct CapturePlan: Equatable, Sendable {
    public let capturedSquare: Square
    public let timeScale: TimeInterval
    public let slowMotionRate: Double

    public var approachDuration: TimeInterval { 0.6 * timeScale }
    public var turnDuration: TimeInterval { 0.15 * timeScale }
    public var windupDuration: TimeInterval { 0.25 * timeScale }
    public var slowWindupDuration: TimeInterval { 0.25 * timeScale / slowMotionRate }
    public var slowFallDuration: TimeInterval { 0.35 * timeScale / slowMotionRate }
    public var normalFallDuration: TimeInterval { 0.2 * timeScale }
    public var impactDelay: TimeInterval { windupDuration + slowWindupDuration }
    public var fallDuration: TimeInterval { slowFallDuration + normalFallDuration }
    public var holdDuration: TimeInterval { 0.6 * timeScale }
    public var fadeDuration: TimeInterval { 0.8 * timeScale }
    public var advanceDuration: TimeInterval { 0.2 * timeScale }
    public var duration: TimeInterval {
        approachDuration + turnDuration + impactDelay + fallDuration + holdDuration + fadeDuration + advanceDuration
    }

    public static func make(move: Move, before: Position, fast: Bool, reducedMotion: Bool = false) -> CapturePlan? {
        guard let attacker = before[move.from] else { return nil }
        let capturedSquare: Square
        if let victim = before[move.to], victim.side != attacker.side {
            capturedSquare = move.to
        } else if attacker.kind == .pawn, move.from.file != move.to.file, before[move.to] == nil,
                  before.legalMoves().contains(move),
                  let square = Square(file: move.to.file, rank: move.from.rank),
                  before[square] == Piece(kind: .pawn, side: attacker.side == .white ? .black : .white) {
            capturedSquare = square
        } else { return nil }
        return CapturePlan(capturedSquare: capturedSquare, timeScale: fast ? 0.4 : 1,
                           slowMotionRate: fast || reducedMotion ? 1 : 0.35)
    }
}
