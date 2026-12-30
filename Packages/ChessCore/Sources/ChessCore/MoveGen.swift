private let knightOffsets = [
    (1, 2), (2, 1), (2, -1), (1, -2),
    (-1, -2), (-2, -1), (-2, 1), (-1, 2)
]
private let bishopDirections = [(1, 1), (1, -1), (-1, -1), (-1, 1)]
private let rookDirections = [(1, 0), (0, -1), (-1, 0), (0, 1)]
private let kingOffsets = bishopDirections + rookDirections
private let cornerRights: [(Int, Character)] = [(0, "Q"), (7, "K"), (56, "q"), (63, "k")]

extension Position {
    public func legalMoves() -> [Move] {
        pseudoLegalMoves().filter { !applyingUnchecked($0).isInCheck(for: sideToMove) }
    }

    public func applying(_ move: Move) -> Position? {
        guard pseudoLegalMoves().contains(move) else { return nil }
        let next = applyingUnchecked(move)
        return next.isInCheck(for: sideToMove) ? nil : next
    }

    public var isInCheck: Bool {
        isInCheck(for: sideToMove)
    }

    private func isInCheck(for side: Side) -> Bool {
        guard let index = board.firstIndex(of: Piece(kind: .king, side: side)) else { return true }
        return isAttacked(Square(file: index % 8, rank: index / 8)!, by: side.opposite)
    }

    private func isAttacked(_ square: Square, by side: Side) -> Bool {
        let pawnRank = square.rank + (side == .white ? -1 : 1)
        for file in [square.file - 1, square.file + 1] {
            if let from = Square(file: file, rank: pawnRank),
               self[from] == Piece(kind: .pawn, side: side) { return true }
        }
        for (df, dr) in knightOffsets {
            if let from = Square(file: square.file + df, rank: square.rank + dr),
               self[from] == Piece(kind: .knight, side: side) { return true }
        }
        for (df, dr) in kingOffsets {
            if let from = Square(file: square.file + df, rank: square.rank + dr),
               self[from] == Piece(kind: .king, side: side) { return true }
        }
        for (df, dr) in kingOffsets {
            var file = square.file + df
            var rank = square.rank + dr
            while let from = Square(file: file, rank: rank) {
                if let piece = self[from] {
                    let slider: PieceKind = df == 0 || dr == 0 ? .rook : .bishop
                    if piece.side == side && (piece.kind == slider || piece.kind == .queen) {
                        return true
                    }
                    break
                }
                file += df
                rank += dr
            }
        }
        return false
    }

    private func pseudoLegalMoves() -> [Move] {
        var moves: [Move] = []
        for index in board.indices {
            guard let piece = board[index], piece.side == sideToMove else { continue }
            let from = Square(file: index % 8, rank: index / 8)!
            switch piece.kind {
            case .pawn:
                appendPawnMoves(from: from, into: &moves)
            case .knight, .king:
                let offsets = piece.kind == .knight ? knightOffsets : kingOffsets
                for (df, dr) in offsets {
                    guard let to = Square(file: from.file + df, rank: from.rank + dr) else { continue }
                    if let target = self[to], target.side == sideToMove || target.kind == .king { continue }
                    moves.append(Move(from: from, to: to))
                }
                if piece.kind == .king {
                    appendCastlingMoves(from: from, into: &moves)
                }
            case .bishop, .rook, .queen:
                let directions = piece.kind == .bishop ? bishopDirections
                    : piece.kind == .rook ? rookDirections : kingOffsets
                for (df, dr) in directions {
                    var file = from.file + df
                    var rank = from.rank + dr
                    while let to = Square(file: file, rank: rank) {
                        if let target = self[to] {
                            if target.side != sideToMove && target.kind != .king {
                                moves.append(Move(from: from, to: to))
                            }
                            break
                        }
                        moves.append(Move(from: from, to: to))
                        file += df
                        rank += dr
                    }
                }
            }
        }
        return moves
    }

    private func appendPawnMoves(from: Square, into moves: inout [Move]) {
        let step = sideToMove == .white ? 1 : -1
        if let one = Square(file: from.file, rank: from.rank + step), self[one] == nil {
            appendPawnMove(from: from, to: one, into: &moves)
            let startRank = sideToMove == .white ? 1 : 6
            if from.rank == startRank,
               let two = Square(file: from.file, rank: from.rank + 2 * step), self[two] == nil {
                moves.append(Move(from: from, to: two))
            }
        }
        for file in [from.file - 1, from.file + 1] {
            guard let to = Square(file: file, rank: from.rank + step) else { continue }
            if let target = self[to] {
                if target.side != sideToMove && target.kind != .king {
                    appendPawnMove(from: from, to: to, into: &moves)
                }
            } else if to == enPassant, from.rank == (sideToMove == .white ? 4 : 3),
                      self[Square(file: to.file, rank: from.rank)!] == Piece(kind: .pawn, side: sideToMove.opposite) {
                moves.append(Move(from: from, to: to))
            }
        }
    }

    private func appendPawnMove(from: Square, to: Square, into moves: inout [Move]) {
        if to.rank == 0 || to.rank == 7 {
            for kind in [PieceKind.queen, .rook, .bishop, .knight] {
                moves.append(Move(from: from, to: to, promotion: kind))
            }
        } else {
            moves.append(Move(from: from, to: to))
        }
    }

    private func appendCastlingMoves(from: Square, into moves: inout [Move]) {
        let rank = sideToMove == .white ? 0 : 7
        guard from.file == 4, from.rank == rank,
              !isAttacked(from, by: sideToMove.opposite) else { return }
        for kingside in [true, false] {
            let right: Character = sideToMove == .white ? (kingside ? "K" : "Q") : (kingside ? "k" : "q")
            let rook = Square(file: kingside ? 7 : 0, rank: rank)!
            let path = kingside ? [5, 6] : [1, 2, 3]
            let transit = Square(file: kingside ? 5 : 3, rank: rank)!
            let to = Square(file: kingside ? 6 : 2, rank: rank)!
            guard castlingRights.contains(right), self[rook] == Piece(kind: .rook, side: sideToMove),
                  path.allSatisfy({ self[Square(file: $0, rank: rank)!] == nil }),
                  !isAttacked(transit, by: sideToMove.opposite),
                  !isAttacked(to, by: sideToMove.opposite) else { continue }
            moves.append(Move(from: from, to: to))
        }
    }

    // Internal: the caller must have validated the move. Perft avoids validating it twice.
    func applyingUnchecked(_ move: Move) -> Position {
        let from = move.from.rank * 8 + move.from.file
        let to = move.to.rank * 8 + move.to.file
        let piece = board[from]!
        let captured = board[to]
        var next = self
        next.board[from] = nil
        next.board[to] = Piece(kind: move.promotion ?? piece.kind, side: piece.side)
        if piece.kind == .pawn, move.to == enPassant, captured == nil, move.from.file != move.to.file {
            next.board[move.from.rank * 8 + move.to.file] = nil
        }
        if piece.kind == .king {
            next.castlingRights.removeAll { piece.side == .white ? ($0 == "K" || $0 == "Q") : ($0 == "k" || $0 == "q") }
            if abs(move.to.file - move.from.file) == 2 {
                let rookFrom = move.from.rank * 8 + (move.to.file == 6 ? 7 : 0)
                let rookTo = move.from.rank * 8 + (move.to.file == 6 ? 5 : 3)
                next.board[rookTo] = next.board[rookFrom]
                next.board[rookFrom] = nil
            }
        }
        for (corner, right) in cornerRights where from == corner || to == corner {
            next.castlingRights.removeAll { $0 == right }
        }
        next.enPassant = piece.kind == .pawn && abs(move.to.rank - move.from.rank) == 2
            ? Square(file: move.from.file, rank: (move.from.rank + move.to.rank) / 2) : nil
        next.halfmoveClock = piece.kind == .pawn || captured != nil ? 0 : halfmoveClock + 1
        next.fullmoveNumber = fullmoveNumber + (sideToMove == .black ? 1 : 0)
        next.sideToMove = sideToMove.opposite
        return next
    }
}
