import Foundation

public enum PGNError: Error, Sendable {
    case malformed
    case invalidFEN
    case invalidSAN(String)
}

extension Game {
    public var pgn: String {
        var exportTags = tags
        if start.fen != Position.start.fen {
            exportTags["SetUp"] = "1"
            exportTags["FEN"] = start.fen
        }
        let result = resultMarker
        exportTags["Result"] = result
        let header = exportTags.keys.sorted().map { key in
            let value = exportTags[key]!
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            return "[\(key) \"\(value)\"]"
        }.joined(separator: "\n")

        var position = start
        var tokens: [String] = []
        for (index, move) in moves.enumerated() {
            if position.sideToMove == .white {
                tokens.append("\(position.fullmoveNumber).")
            } else if index == 0 {
                tokens.append("\(position.fullmoveNumber)...")
            }
            tokens.append(position.san(move))
            position = position.applyingUnchecked(move)
        }
        tokens.append(result)
        return header + "\n\n" + tokens.joined(separator: " ")
    }

    public init(pgn: String) throws {
        var reader = PGNReader(characters: Array(pgn))
        let (tags, tokens) = try reader.read()
        let start: Position
        if let fen = tags["FEN"] {
            guard let position = Position(fen: fen) else { throw PGNError.invalidFEN }
            start = position
        } else {
            guard tags["SetUp"] != "1" else { throw PGNError.invalidFEN }
            start = .start
        }
        self.init(start: start)
        var finalResult = tags["Result"]
        for raw in tokens {
            // Move numbers may be separate ("12...") or attached ("12...Nf6").
            let token = raw.contains(".") ? String(raw.drop(while: { $0.isNumber || $0 == "." })) : raw
            if token.isEmpty { continue }
            if ["1-0", "0-1", "1/2-1/2", "*"].contains(token) {
                if token != "*" || finalResult == nil { finalResult = token }
                break
            }
            guard let move = position.move(san: token) else { throw PGNError.invalidSAN(token) }
            try play(move)
        }
        self.tags = tags
        self.tags["Result"] = finalResult
        if status != .ongoing { self.tags["Result"] = resultMarker }
    }

    public var resultMarker: String {
        switch status {
        case .ongoing: tags["Result"] ?? "*"
        case .checkmate(let winner): winner == .white ? "1-0" : "0-1"
        case .draw: "1/2-1/2"
        }
    }
}

private struct PGNReader {
    let characters: [Character]
    private var index = 0

    init(characters: [Character]) {
        self.characters = characters
    }

    mutating func read() throws -> (tags: [String: String], tokens: [String]) {
        var tags: [String: String] = [:]
        var tokens: [String] = []
        var token = ""
        var variationDepth = 0
        while index < characters.count {
            let character = characters[index]
            if character.isWhitespace || "{}();[$".contains(character) {
                if !token.isEmpty { tokens.append(token); token = "" }
            }
            switch character {
            case ";":
                while index < characters.count, !characters[index].isNewline { index += 1 }
            case "{":
                index += 1
                while index < characters.count, characters[index] != "}" { index += 1 }
                guard index < characters.count else { throw PGNError.malformed }
                index += 1
            case "(":
                variationDepth += 1
                index += 1
            case ")":
                guard variationDepth > 0 else { throw PGNError.malformed }
                variationDepth -= 1
                index += 1
            case "}":
                throw PGNError.malformed
            default:
                if variationDepth > 0 {
                    index += 1
                } else if character == "[" {
                    let (key, value) = try readTag()
                    tags[key] = value
                } else if character == "$" {
                    index += 1
                    let digitsStart = index
                    while index < characters.count, characters[index].isNumber { index += 1 }
                    guard index > digitsStart else { throw PGNError.malformed }
                } else {
                    if !character.isWhitespace { token.append(character) }
                    index += 1
                }
            }
        }
        guard variationDepth == 0 else { throw PGNError.malformed }
        if !token.isEmpty { tokens.append(token) }
        return (tags, tokens)
    }

    private mutating func readTag() throws -> (String, String) {
        index += 1
        skipWhitespace()
        var key = ""
        while index < characters.count,
              !characters[index].isWhitespace, characters[index] != "\"", characters[index] != "]" {
            key.append(characters[index])
            index += 1
        }
        skipWhitespace()
        guard !key.isEmpty, index < characters.count, characters[index] == "\"" else {
            throw PGNError.malformed
        }
        index += 1
        var value = ""
        while index < characters.count, characters[index] != "\"" {
            if characters[index] == "\\" {
                index += 1
                guard index < characters.count, characters[index] == "\\" || characters[index] == "\"" else {
                    throw PGNError.malformed
                }
            }
            value.append(characters[index])
            index += 1
        }
        guard index < characters.count else { throw PGNError.malformed }
        index += 1
        skipWhitespace()
        guard index < characters.count, characters[index] == "]" else { throw PGNError.malformed }
        index += 1
        return (key, value)
    }

    private mutating func skipWhitespace() {
        while index < characters.count, characters[index].isWhitespace { index += 1 }
    }
}
