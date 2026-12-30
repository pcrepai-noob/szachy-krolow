import ChessCore

/// UCI scores are relative to the side to move in the searched position.
public struct Evaluation: Sendable {
    public let centipawns: Int?
    public let mateIn: Int?
    public let pv: [Move]
}
