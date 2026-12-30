import ChessCore
import Foundation

public struct EngineMoveSource: MoveSource {
    private let engine: Engine
    private let level: EngineLevel

    private let sessionID: UUID

    public init(engine: Engine, level: EngineLevel, sessionID: UUID = UUID()) {
        self.sessionID = sessionID
        self.engine = engine
        self.level = level
    }

    public func move(for game: Game) async throws -> Move {
        try await engine.bestMove(game: game, sessionID: sessionID, level: level)
    }
}
