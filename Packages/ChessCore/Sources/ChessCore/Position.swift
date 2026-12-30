public struct Position: Sendable {
    public static let start = Position(
        fen: "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
    )!

    var board: [Piece?]
    var castlingRights: String
    var enPassant: Square?
    var halfmoveClock: Int
    var fullmoveNumber: Int
    public var sideToMove: Side

    public subscript(_ square: Square) -> Piece? {
        board[square.rank * 8 + square.file]
    }
}
