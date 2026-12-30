extension Position {
    public init?(fen: String) {
        let fields = fen.split(separator: " ")
        guard fields.count == 6 else { return nil }
        let rows = fields[0].split(separator: "/", omittingEmptySubsequences: false)
        guard rows.count == 8 else { return nil }

        var board = [Piece?](repeating: nil, count: 64)
        for (rowIndex, row) in rows.enumerated() {
            var file = 0
            for symbol in row.utf8 {
                if (49...56).contains(symbol) {
                    file += Int(symbol - 48)
                } else {
                    guard file < 8 else { return nil }
                    let isWhite = (65...90).contains(symbol)
                    let lower = isWhite ? symbol + 32 : symbol
                    guard let kind = PieceKind(fenSymbol: lower) else { return nil }
                    board[(7 - rowIndex) * 8 + file] = Piece(
                        kind: kind, side: isWhite ? .white : .black
                    )
                    file += 1
                }
                guard file <= 8 else { return nil }
            }
            guard file == 8 else { return nil }
        }

        let side: Side
        switch fields[1] {
        case "w": side = .white
        case "b": side = .black
        default: return nil
        }

        let rights = fields[2] == "-" ? "" : String(fields[2])
        guard rights.allSatisfy({ "KQkq".contains($0) }),
              Set(rights).count == rights.count else { return nil }

        let enPassant: Square?
        if fields[3] == "-" {
            enPassant = nil
        } else {
            guard let square = Square(String(fields[3])),
                  square.rank == 2 || square.rank == 5 else { return nil }
            enPassant = square
        }

        guard fields[4].utf8.allSatisfy({ (48...57).contains($0) }),
              let halfmoveClock = Int(fields[4]),
              fields[5].utf8.allSatisfy({ (48...57).contains($0) }),
              let fullmoveNumber = Int(fields[5]), fullmoveNumber >= 1 else { return nil }

        self.board = board
        self.sideToMove = side
        self.castlingRights = rights
        self.enPassant = enPassant
        self.halfmoveClock = halfmoveClock
        self.fullmoveNumber = fullmoveNumber
    }

    public var fen: String {
        var rows: [String] = []
        for rank in stride(from: 7, through: 0, by: -1) {
            var symbols: [UInt8] = []
            var empty = 0
            for file in 0..<8 {
                if let piece = board[rank * 8 + file] {
                    if empty > 0 {
                        symbols.append(UInt8(empty + 48))
                        empty = 0
                    }
                    let symbol = piece.kind.fenSymbol
                    symbols.append(piece.side == .white ? symbol - 32 : symbol)
                } else {
                    empty += 1
                }
            }
            if empty > 0 {
                symbols.append(UInt8(empty + 48))
            }
            rows.append(String(decoding: symbols, as: UTF8.self))
        }
        let side = sideToMove == .white ? "w" : "b"
        let rights = castlingRights.isEmpty ? "-" : castlingRights
        let target = enPassant?.algebraic ?? "-"
        return "\(rows.joined(separator: "/")) \(side) \(rights) \(target) \(halfmoveClock) \(fullmoveNumber)"
    }
}
