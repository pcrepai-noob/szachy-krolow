public func perft(_ p: Position, depth: Int) -> Int {
    precondition(depth >= 0)
    if depth == 0 { return 1 }
    let moves = p.legalMoves()
    if depth == 1 { return moves.count }
    return moves.reduce(0) { count, move in
        count + perft(p.applyingUnchecked(move), depth: depth - 1)
    }
}
