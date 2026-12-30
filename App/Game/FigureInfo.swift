import ChessCore
import Foundation
import GameFlow

struct FigureInfo: Decodable, Identifiable, Sendable {
    let name: String
    let title: String
    let years: String
    let bio: String
    let battle: String
    let portrait: String
    let historical: Bool

    var id: String { portrait }
    var isQueen: Bool { portrait == "royal_pl.jpg" || portrait == "royal_tk.jpg" }
    var nameWithYears: String {
        historical && !years.isEmpty ? "\(name) · \(years)" : name
    }
    var portraitURL: URL? {
        Bundle.main.url(forResource: portrait, withExtension: nil, subdirectory: "portraits")
    }

    static func lookup(piece: Piece, chapterID: String? = nil) -> FigureInfo? {
        let nameKey = BattlefieldArmy.forSide(piece.side).nameKey(for: piece.kind)
        if piece.kind == .queen {
            let white = piece.side == .white
            return FigureInfo(name: L.text(nameKey),
                              title: L.text("queen.title"), years: "",
                              bio: white ? L.text("queen.white") : L.text("queen.black"),
                              battle: L.text("queen.moves"),
                              portrait: white ? "royal_pl.jpg" : "royal_tk.jpg", historical: false)
        }
        let key = String(nameKey.dropFirst("figure.".count))
        let prefix = chapterID.flatMap { $0 == "grunwald-1410" ? nil : $0 + "." } ?? ""
        guard let item = figures[prefix + key] else { return nil }
        return FigureInfo(name: item.historical ? item.name : L.text(item.name), title: L.text(item.title),
                          years: item.years, bio: L.text(item.bio), battle: L.text(item.battle),
                          portrait: item.portrait, historical: item.historical)
    }

    private struct Catalogue: Decodable {
        let figures: [String: FigureInfo]
    }

    private static let figures: [String: FigureInfo] = {
        guard let url = Bundle.main.url(forResource: "figury", withExtension: "json", subdirectory: "portraits"),
              let data = try? Data(contentsOf: url),
              let catalogue = try? JSONDecoder().decode(Catalogue.self, from: data) else { return [:] }
        return catalogue.figures
    }()
}
