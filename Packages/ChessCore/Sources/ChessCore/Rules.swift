public enum DrawReason: Equatable, Sendable {
    case stalemate, fiftyMove, threefold, insufficientMaterial
}

public enum GameStatus: Equatable, Sendable {
    case ongoing
    case checkmate(winner: Side)
    case draw(DrawReason)
}

extension Position {
    public var status: GameStatus {
        if legalMoves().isEmpty {
            return isInCheck ? .checkmate(winner: sideToMove.opposite) : .draw(.stalemate)
        }
        if halfmoveClock >= 100 { return .draw(.fiftyMove) }
        if hasInsufficientMaterial { return .draw(.insufficientMaterial) }
        return .ongoing
    }

    private var hasInsufficientMaterial: Bool {
        var knights = 0
        var bishops = 0
        var bishopColors: Set<Int> = []
        for (index, piece) in board.enumerated() {
            guard let piece else { continue }
            switch piece.kind {
            case .king: continue
            case .knight: knights += 1
            case .bishop:
                bishops += 1
                bishopColors.insert((index % 8 + index / 8) % 2)
            case .pawn, .rook, .queen: return false
            }
        }
        if knights > 0 { return knights == 1 && bishops == 0 }
        return bishopColors.count <= 1
    }
}
