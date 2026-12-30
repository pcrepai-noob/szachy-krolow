import CStockfish
import CryptoKit
import ChessCore
import Foundation

public enum EngineError: Error, Sendable {
    case missingNetwork(URL)
    case invalidPosition
    case invalidDepth
    case invalidLevel
    case busy
    case networkAlreadyConfigured
    case bridgeUnavailable
    case endOfOutput
    case noMove
    case missingEvaluation
}

public actor Engine {
    private let netsDirectory: URL
    private let owner = UUID()

    public init(netsDirectory: URL) {
        self.netsDirectory = netsDirectory.standardizedFileURL
    }

    public func start() async throws {
        try await UCISession.shared.start(netsDirectory: netsDirectory)
    }

    public func bestMove(fen: String, level: EngineLevel) async throws -> Move {
        guard let position = Position(fen: fen) else { throw EngineError.invalidPosition }
        return try await bestMove(game: Game(start: position), sessionID: UUID(), level: level)
    }

    func bestMove(game: Game, sessionID: UUID, level: EngineLevel) async throws -> Move {
        guard level.moveTimeMs > 0, level.elo.map({ (1320...3190).contains($0) }) ?? true else {
            throw EngineError.invalidLevel
        }
        try Task.checkCancellation()
        var generator = SystemRandomNumberGenerator()
        if let move = level.randomMove(in: game.position, using: &generator) { return move }
        let result = try await UCISession.shared.search(
            netsDirectory: netsDirectory, owner: owner, game: game, sessionID: sessionID,
            level: level, go: level.go
        )
        guard let move = result.move, game.position.legalMoves().contains(move) else {
            throw EngineError.noMove
        }
        return move
    }

    public func evaluate(fen: String, depth: Int) async throws -> Evaluation {
        guard let position = Position(fen: fen) else { throw EngineError.invalidPosition }
        guard depth > 0 else { throw EngineError.invalidDepth }
        let result = try await UCISession.shared.search(
            netsDirectory: netsDirectory, owner: owner, game: Game(start: position), sessionID: UUID(),
            level: .full, go: "go depth \(depth)"
        )
        guard let evaluation = result.evaluation else { throw EngineError.missingEvaluation }
        return evaluation
    }

    /// Cancels this engine's search and consumes its bestmove before returning.
    public func stop() async {
        await UCISession.shared.stop(owner: owner)
    }
}

private struct SearchResult: Sendable {
    let move: Move?
    let evaluation: Evaluation?
}

struct SearchHistory {
    private var current: UUID?

    mutating func begin(_ sessionID: UUID) -> Bool {
        defer { current = sessionID }
        return current != sessionID
    }

    // The existing C++ UCIEngine::position replays all moves after this FEN.
    static func position(_ game: Game) -> String {
        let start = "position fen " + game.start.fen
        return game.moves.isEmpty ? start : start + " moves " + game.moves.map(\.uci).joined(separator: " ")
    }
}

/// The C ABI owns one runtime. All Engine instances use this single UCI consumer.
private actor UCISession {
    private var history = SearchHistory()
    static let shared = UCISession()
    private let reader = DispatchQueue(label: "studio.gotdeveloper.stockfish.read")
    private var startup: Task<Void, Error>?
    private var networkPath: String?
    private var active: (id: UUID, owner: UUID, task: Task<SearchResult, Error>)?

    func start(netsDirectory: URL) async throws {
        let network = netsDirectory.appendingPathComponent("nn-1a298aa575a0.nnue")
        guard !network.path.contains(where: { $0 == "\n" || $0 == "\r" || $0 == "\0" }),
              FileManager.default.isReadableFile(atPath: network.path) else {
            throw EngineError.missingNetwork(network)
        }
        // The native engine calls exit() if its evaluation file cannot be loaded.
        if networkPath != network.path {
            guard let bytes = try? Data(contentsOf: network, options: .mappedIfSafe),
                  SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined()
                    == "1a298aa575a085434d29027978dc36867fe9c5bcea9376654b7a8eba1e52dfc2"
            else { throw EngineError.missingNetwork(network) }
        }
        if let networkPath, networkPath != network.path {
            throw EngineError.networkAlreadyConfigured
        }
        if let startup {
            try await startup.value
            return
        }
        networkPath = network.path
        let task = Task { try await initialize(networkPath: network.path) }
        startup = task
        do {
            try await task.value
        } catch {
            startup = nil
            networkPath = nil
            throw error
        }
    }

    private func initialize(networkPath: String) async throws {
        guard sf_start() == 1 else { throw EngineError.bridgeUnavailable }
        try send("uci")
        while try await readLine() != "uciok" {}
        try send("setoption name Threads value \(max(1, ProcessInfo.processInfo.activeProcessorCount - 2))")
        try send("setoption name Hash value 64")
        try send("setoption name EvalFile value \(networkPath)")
        try send("isready")
        while try await readLine() != "readyok" {}
    }

    func search(netsDirectory: URL, owner: UUID, game: Game, sessionID: UUID, level: EngineLevel, go: String) async throws -> SearchResult {
        try Task.checkCancellation()
        guard active == nil else { throw EngineError.busy }
        let id = UUID()
        // Register before awaiting startup, so stop() also sees a pending search.
        let task = Task {
            try await start(netsDirectory: netsDirectory)
            return try await runSearch(game: game, sessionID: sessionID, level: level, go: go)
        }
        active = (id, owner, task)
        defer {
            if active?.id == id { active = nil }
        }
        return try await withTaskCancellationHandler {
            let result = try await task.value
            try Task.checkCancellation()
            return result
        } onCancel: {
            Task { await self.stop(owner: owner, id: id) }
        }
    }

    func stop(owner: UUID, id: UUID? = nil) async {
        guard let search = active, search.owner == owner, id == nil || search.id == id else { return }
        search.task.cancel()
        try? send("stop")
        _ = try? await search.task.value
        if active?.id == search.id { active = nil }
    }

    private func runSearch(game: Game, sessionID: UUID, level: EngineLevel, go: String) async throws -> SearchResult {
        try Task.checkCancellation()
        if history.begin(sessionID) { try send("ucinewgame") }
        // All callers share one UCI process, including full-strength evaluations.
        try send("setoption name Skill Level value \(level.skill)")
        try send("setoption name UCI_LimitStrength value \(level.elo == nil ? "false" : "true")")
        if let elo = level.elo { try send("setoption name UCI_Elo value \(elo)") }
        try send(SearchHistory.position(game))
        try send(go)
        var evaluation: Evaluation?
        while true {
            // Cancellation must still drain bestmove, otherwise the next search reads stale output.
            let line = try await readLine()
            if let score = Self.parseEvaluation(line) { evaluation = score }
            let fields = line.split(separator: " ")
            if fields.first == "bestmove" {
                try Task.checkCancellation()
                let move = fields.count > 1 ? Move(uci: String(fields[1])) : nil
                return SearchResult(move: move, evaluation: evaluation)
            }
        }
    }

    private func send(_ command: String) throws {
        guard sf_send(command) == 1 else { throw EngineError.bridgeUnavailable }
    }

    private func readLine() async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            reader.async {
                var line = ""
                var buffer = [CChar](repeating: 0, count: 8192)
                while true {
                    let count = sf_read_line(&buffer, Int32(buffer.count))
                    guard count > 0 else {
                        continuation.resume(throwing: EngineError.endOfOutput)
                        return
                    }
                    let bytes = buffer.prefix(Int(count)).map { UInt8(bitPattern: $0) }
                    line += String(decoding: bytes, as: UTF8.self)
                    if bytes.last == 10 {
                        continuation.resume(returning: line.trimmingCharacters(in: .newlines))
                        return
                    }
                }
            }
        }
    }

    private static func parseEvaluation(_ line: String) -> Evaluation? {
        let fields = line.split(separator: " ")
        guard fields.first == "info", let score = fields.firstIndex(of: "score"),
              score + 2 < fields.count, let value = Int(fields[score + 2]) else { return nil }
        let kind = fields[score + 1]
        guard kind == "cp" || kind == "mate" else { return nil }
        let pv = fields.firstIndex(of: "pv").map { index in
            fields[(index + 1)...].compactMap { Move(uci: String($0)) }
        } ?? []
        return Evaluation(centipawns: kind == "cp" ? value : nil, mateIn: kind == "mate" ? value : nil, pv: pv)
    }
}
