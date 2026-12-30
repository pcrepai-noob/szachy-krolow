import ChessCore

extension Problem {
    /// All continuations of a prefix. On the defender's turn this must be the full legal set.
    public func choices(after moves: [String]) -> [String] {
        let options = lines.compactMap { line -> String? in
            guard line.count > moves.count, line.starts(with: moves) else { return nil }
            return line[moves.count]
        }
        return Set(options).sorted()
    }

    public func validate() throws {
        let error = CatalogError.invalid(name)
        guard (1...5).contains(mateIn), !lines.isEmpty, Set(lines).count == lines.count,
              let start = Position(fen: fen), start.fen == fen,
              let turn = Int(fen.split(separator: " ")[5]), (1...10000).contains(turn),
              let clock = Int(fen.split(separator: " ")[4]), clock < 100,
              fen.prefix(while: { $0 != " " }).filter({ $0 == "K" }).count == 1,
              fen.prefix(while: { $0 != " " }).filter({ $0 == "k" }).count == 1, start.status == .ongoing
        else { throw error }
        for line in lines {
            guard line.count == mateIn*2-1 else { throw error }
            var game = Game(start: start)
            for (index, uci) in line.enumerated() {
                let allowed = choices(after: Array(line.prefix(index)))
                guard game.status == .ongoing, let move = Move(uci: uci), move.uci == uci
                else { throw error }
                if index.isMultiple(of: 2) {
                    guard allowed.count == 1 else { throw error }
                } else {
                    guard Set(allowed) == Set(game.position.legalMoves().map(\.uci))
                    else { throw error }
                }
                do { try game.play(move) } catch { throw CatalogError.invalid(name) }
            }
            guard game.status == .checkmate(winner: start.sideToMove) else { throw error }
        }
    }
}

public enum Attempt: Equatable, Sendable {
    case illegal
    case tryAgain
    case replied(Move)
    case solved
    case finished
    case invalidData
}

/// Creates its own chess game. The caller handles taps, promotions and display timing.
public struct PuzzleSession: Sendable {
    public let problem: Problem
    public let human: Side
    public private(set) var game: Game
    public var solved: Bool { game.status == .checkmate(winner: human) }

    public init(_ problem: Problem) throws {
        try problem.validate()
        guard let start = Position(fen: problem.fen) else { throw CatalogError.invalid(problem.name) }
        self.problem = problem
        human = start.sideToMove
        game = Game(start: start)
    }

    /// The zero-based line index lets a second attempt explore a different legal defence.
    /// No state is committed for incorrect moves or corrupt data.
    public mutating func submit(_ move: Move, line index: Int = 0) -> Attempt {
        guard !solved else { return .finished }
        guard game.position.sideToMove == human, game.position.legalMoves().contains(move)
        else { return .illegal }
        let prefix = game.moves.map(\.uci) + [move.uci]
        guard let fallback = problem.lines.first(where: { $0.starts(with: prefix) })
        else { return .tryAgain }
        let chosen = problem.lines.indices.contains(index) && problem.lines[index].starts(with: prefix)
            ? problem.lines[index] : fallback
        var next = game
        do {
            try next.play(move)
            if prefix.count == chosen.count {
                guard next.status == .checkmate(winner: human) else { return .invalidData }
                game = next
                return .solved
            }
            guard let reply = Move(uci: chosen[prefix.count]) else { return .invalidData }
            try next.play(reply)
            guard next.status == .ongoing else { return .invalidData }
            game = next
            return .replied(reply)
        } catch { return .invalidData }
    }
}
