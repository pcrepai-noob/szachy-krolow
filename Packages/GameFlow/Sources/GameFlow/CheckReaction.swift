import ChessCore

public enum CheckReaction {
    public static func attacker(in position: Position, preferring movedSquare: Square? = nil) -> Square? {
        guard position.isInCheck else { return nil }
        let squares = (0..<8).flatMap { rank in (0..<8).map { Square(file: $0, rank: rank)! } }
        guard let king = squares.first(where: { position[$0] == Piece(kind: .king, side: position.sideToMove) }) else { return nil }
        let attackers = squares.filter { from in
            guard let piece = position[from], piece.side != position.sideToMove else { return false }
            let dx = king.file - from.file, dy = king.rank - from.rank
            switch piece.kind {
            case .pawn: return abs(dx) == 1 && dy == (piece.side == .white ? 1 : -1)
            case .knight: return abs(dx) * abs(dy) == 2
            case .king: return max(abs(dx), abs(dy)) == 1
            case .rook, .bishop, .queen:
                let straight = dx == 0 || dy == 0
                let diagonal = abs(dx) == abs(dy)
                guard (piece.kind != .rook || straight), (piece.kind != .bishop || diagonal),
                      straight || diagonal else { return false }
                let stepX = dx.signum(), stepY = dy.signum()
                let distance = max(abs(dx), abs(dy))
                return (1..<distance).allSatisfy { step in
                    position[Square(file: from.file + stepX * step, rank: from.rank + stepY * step)!] == nil
                }
            }
        }
        if let movedSquare, attackers.contains(movedSquare) { return movedSquare }
        return attackers.first
    }
}
