import ChessCore
import Foundation

public struct MovePlan: Equatable, Sendable {
    public enum Style: Equatable, Sendable { case walk, jump, slide }

    public let duration: TimeInterval
    public let style: Style

    public init(duration: TimeInterval, style: Style) {
        self.duration = duration
        self.style = style
    }

    /// Visual offset only. The guard crosses behind the king during castling.
    public static func castlingOffset(rank: Int, progress: Float) -> Float {
        let t = min(1, max(0, progress))
        let sign: Float = rank == 0 ? 1 : -1
        let ramp = min(1, min(t / 0.28, (1 - t) / 0.20))
        return sign * 1.04 * ramp * ramp * (3 - 2 * ramp)
    }

    /// Reach the destination file before closing the gap to the back rank.
    public static func castlingFileProgress(_ progress: Float) -> Float {
        min(1, max(0, progress / 0.80))
    }

    public static func make(move: Move, piece: Piece, fast: Bool) -> MovePlan {
        if fast { return MovePlan(duration: 0.25, style: .slide) }
        if piece.kind == .knight { return MovePlan(duration: 1.2, style: .jump) }
        // A diagonal step is one square; castling is two.
        let squares = max(abs(move.to.file - move.from.file), abs(move.to.rank - move.from.rank))
        return MovePlan(duration: TimeInterval(min(2, max(1, squares))), style: .walk)
    }
}
