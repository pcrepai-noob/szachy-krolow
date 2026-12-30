public enum Side: Hashable, Sendable {
    case white, black

    public var opposite: Side {
        self == .white ? .black : .white
    }
}

public enum PieceKind: Hashable, Sendable, CaseIterable {
    case pawn, knight, bishop, rook, queen, king

    init?(fenSymbol: UInt8) {
        switch fenSymbol {
        case UInt8(ascii: "p"): self = .pawn
        case UInt8(ascii: "n"): self = .knight
        case UInt8(ascii: "b"): self = .bishop
        case UInt8(ascii: "r"): self = .rook
        case UInt8(ascii: "q"): self = .queen
        case UInt8(ascii: "k"): self = .king
        default: return nil
        }
    }

    var fenSymbol: UInt8 {
        switch self {
        case .pawn: UInt8(ascii: "p")
        case .knight: UInt8(ascii: "n")
        case .bishop: UInt8(ascii: "b")
        case .rook: UInt8(ascii: "r")
        case .queen: UInt8(ascii: "q")
        case .king: UInt8(ascii: "k")
        }
    }
}

public struct Piece: Hashable, Sendable {
    public let kind: PieceKind
    public let side: Side

    public init(kind: PieceKind, side: Side) {
        self.kind = kind
        self.side = side
    }
}

public struct Square: Hashable, Sendable {
    public let file: Int
    public let rank: Int

    public init?(file: Int, rank: Int) {
        guard (0...7).contains(file), (0...7).contains(rank) else { return nil }
        self.file = file
        self.rank = rank
    }

    public init?(_ algebraic: String) {
        let bytes = Array(algebraic.utf8)
        guard bytes.count == 2,
              (97...104).contains(bytes[0]),
              (49...56).contains(bytes[1]) else { return nil }
        file = Int(bytes[0] - 97)
        rank = Int(bytes[1] - 49)
    }

    public var algebraic: String {
        String(decoding: [UInt8(97 + file), UInt8(49 + rank)], as: UTF8.self)
    }
}

public struct Move: Hashable, Sendable {
    public let from: Square
    public let to: Square
    public let promotion: PieceKind?

    public init(from: Square, to: Square, promotion: PieceKind? = nil) {
        self.from = from
        self.to = to
        self.promotion = promotion
    }

    public init?(uci: String) {
        let bytes = Array(uci.utf8)
        guard bytes.count == 4 || bytes.count == 5,
              let from = Square(String(decoding: bytes[0..<2], as: UTF8.self)),
              let to = Square(String(decoding: bytes[2..<4], as: UTF8.self)) else { return nil }

        if bytes.count == 5 {
            guard let kind = PieceKind(fenSymbol: bytes[4]),
                  kind != .pawn, kind != .king else { return nil }
            promotion = kind
        } else {
            promotion = nil
        }
        self.from = from
        self.to = to
    }

    public var uci: String {
        let suffix = promotion.map { String(decoding: [$0.fenSymbol], as: UTF8.self) } ?? ""
        return from.algebraic + to.algebraic + suffix
    }
}
