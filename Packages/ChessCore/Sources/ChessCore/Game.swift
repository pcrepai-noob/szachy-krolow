public struct IllegalMove: Error, Sendable {
    public let move: Move
}

public struct Game: Sendable {
    public private(set) var moves: [Move] = []
    public private(set) var position: Position
    public var tags: [String: String] = [:]
    public let start: Position
    private var repetitions: [String: Int]

    public init(start: Position = .start) {
        self.start = start
        position = start
        repetitions = [start.repetitionKey: 1]
    }

    public var repetitionCount: Int { repetitions[position.repetitionKey, default: 0] }

    public var status: GameStatus {
        let positionalStatus = position.status
        guard positionalStatus == .ongoing else { return positionalStatus }
        return repetitionCount >= 3 ? .draw(.threefold) : .ongoing
    }

    public mutating func play(_ move: Move) throws(IllegalMove) {
        guard status == .ongoing, resultMarker == "*", let next = position.applying(move) else { throw IllegalMove(move: move) }
        position = next
        moves.append(move)
        repetitions[next.repetitionKey, default: 0] += 1
        if tags["Result"] == "*" { tags["Result"] = resultMarker }
    }
}

extension Position {
    var repetitionKey: String {
        // FEN records the target even when no legal capture exists (e.g. a pinned pawn).
        var key = self
        if let target = enPassant, !legalMoves().contains(where: {
            $0.to == target && $0.from.file != target.file && self[$0.from]?.kind == .pawn
        }) { key.enPassant = nil }
        return key.fen.split(separator: " ").prefix(4).joined(separator: " ")
    }
}

public protocol MoveSource: Sendable {
    func move(for game: Game) async throws -> Move
}
