import ChessCore

public enum BattlefieldArmy: String, Sendable {
    case poland = "pl"
    case teutonicOrder = "tk"

    public static func forSide(_ side: Side) -> BattlefieldArmy {
        side == .white ? .poland : .teutonicOrder
    }

    public func nameKey(for kind: PieceKind) -> String {
        Self.names[self]![kind]!
    }

    private static let names: [BattlefieldArmy: [PieceKind: String]] = [
        .poland: [
            .king: "figure.pl.king",
            .queen: "figure.pl.queen",
            .bishop: "figure.pl.bishop",
            .knight: "figure.pl.knight",
            .rook: "figure.pl.rook",
            .pawn: "figure.pl.pawn"
        ],
        .teutonicOrder: [
            .king: "figure.tk.king",
            .queen: "figure.tk.queen",
            .bishop: "figure.tk.bishop",
            .knight: "figure.tk.knight",
            .rook: "figure.tk.rook",
            .pawn: "figure.tk.pawn"
        ]
    ]
}
