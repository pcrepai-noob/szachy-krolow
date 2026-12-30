import ChessCore

public struct EngineLevel: Sendable, Hashable {
    public let nameKey: String
    public let elo: Int?
    public let moveTimeMs: Int
    private var mistakeChance = 0.0
    private var depth: Int?
    var skill: Int { depth == nil ? 20 : 0 }
    var go: String { depth.map { "go depth \($0)" } ?? "go movetime \(moveTimeMs)" }

    public init(nameKey: String, elo: Int?, moveTimeMs: Int) {
        self.nameKey = nameKey
        self.elo = elo
        self.moveTimeMs = moveTimeMs
    }

    public static let all: [EngineLevel] = [
        EngineLevel(nameKey: "level.mieszko", elo: 1320, moveTimeMs: 250),
        EngineLevel(nameKey: "level.chrobry", elo: 1600, moveTimeMs: 400),
        EngineLevel(nameKey: "level.kazimierz", elo: 1900, moveTimeMs: 600),
        EngineLevel(nameKey: "level.jagiello", elo: 2200, moveTimeMs: 800),
        EngineLevel(nameKey: "level.zygmunt", elo: 2600, moveTimeMs: 1000),
        EngineLevel(nameKey: "level.sobieski", elo: nil, moveTimeMs: 1500)
    ]

    public static let full = all[5]

    /// Zero-based chapter order. Vienna uses the ordinary 1320 search.
    public static func squire(battle: Int) -> Self {
        let chances = [0.35, 0.28, 0.20, 0.14, 0.08]
        let beginner = chances.indices.contains(battle)
        var level = Self(nameKey: "campaign.squire", elo: beginner ? nil : all[0].elo,
                         moveTimeMs: all[0].moveTimeMs)
        if beginner {
            level.depth = [1, 1, 2, 2, 3][battle]
            level.mistakeChance = chances[battle]
        }
        return level
    }

    func randomMove(in position: Position, using generator: inout some RandomNumberGenerator) -> Move? {
        guard mistakeChance > 0, Double.random(in: 0..<1, using: &generator) < mistakeChance else { return nil }
        return position.legalMoves().randomElement(using: &generator)
    }
}
