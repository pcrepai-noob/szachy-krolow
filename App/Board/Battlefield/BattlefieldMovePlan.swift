import ChessCore
import GameFlow

enum BattlefieldMovePlan {
    static func make(move: Move, piece: Piece, fast: Bool, reducedMotion: Bool) -> MovePlan {
        if reducedMotion { return MovePlan(duration: 0, style: .slide) }
        return MovePlan.make(move: move, piece: piece, fast: fast)
    }
}
