#if DEBUG || os(macOS)
import ChessCore

/// Local Debug scenarios. macOS also runs the package tests with optimizations.
public enum GrunwaldTrial: String, CaseIterable, Sendable {
    case jump = "skok", shieldBearer = "tarczownik", twoCaptures = "dwa-bicia", mate = "mat"

    public init?(arguments: [String]) {
        guard let i = arguments.firstIndex(of: "-grunwaldProba"), i + 1 < arguments.count else { return nil }
        self.init(rawValue: arguments[i + 1])
    }

    @MainActor public func makeBoard(human: Side) -> ConfirmedBoard {
        let game: Game = switch self {
        case .jump: Game(start: Position(fen: "2kr1b1r/pp1n1ppp/2p1pn2/q7/2BP2b1/2N2N2/PPPBQPPP/2KR3R w - - 0 10")!)
        case .shieldBearer: Game(start: Position(fen: "1nr2rk1/pb3ppp/1p6/3p4/8/3R4/PPQ2PPP/4R1K1 w - - 0 21")!)
        case .twoCaptures: Game()
        case .mate: try! Game(pgn: "1. f3 e5 2. g4 *")
        }
        return ConfirmedBoard(game: game, human: human)
    }

    private var line: [String] {
        switch self {
        case .jump: ["c3d5"]
        case .shieldBearer: ["d3d5"]
        case .twoCaptures: ["e2e4", "d7d5", "e4d5", "d8d5"]
        case .mate: ["d8h4"]
        }
    }

    @MainActor public func play(on board: ConfirmedBoard) async throws -> [(uci: String, elapsed: Duration)] {
        var game = board.game
        var timings: [(String, Duration)] = []
        guard board.ready else { throw CancellationError() }
        for uci in line {
            try Task.checkCancellation()
            let move = Move(uci: uci)!
            let capture = BoardLayout.isCapture(from: move.from, to: move.to, position: game.position)
            try game.play(move)
            let start = ContinuousClock.now
            board.receive(game, human: board.human, selected: nil, preview: nil, playable: true, handoff: false)
            await board.waitForAnimation()
            try Task.checkCancellation()
            guard board.ready else { throw CancellationError() }
            if capture { timings.append((uci, start.duration(to: .now))) }
        }
        return timings
    }
}
#endif
