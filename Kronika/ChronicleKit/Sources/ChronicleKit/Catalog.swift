import Foundation
import ChessCore

public struct Era: Codable, Sendable, Identifiable {
    public let id, title, blurb, accent: String
}

public struct Reference: Codable, Sendable, Identifiable {
    public let id, publisher, title, scope: String
    public let url: URL
}

public struct ReadingPath: Codable, Sendable, Identifiable {
    public let id, title, lead: String
    public let cards: [String]
}

public struct Army: Codable, Sendable, Identifiable {
    public let id, name, role: String
}

public struct StoryCard: Codable, Sendable, Identifiable {
    public let id, when, title, kind, link, body: String
    public let triggers: [Motif]
    public let refs: [String]
}

public struct Reflection: Codable, Sendable {
    public let question, answer: String
    public let refs: [String]
}

public struct Problem: Codable, Sendable {
    public let name, cardID, fen, hint, why: String
    public let mateIn: Int
    public let lines: [[String]]
}

public struct Chapter: Codable, Sendable, Identifiable {
    public let id, eraID, place, date, ruler, title: String
    public let year: Int
    public let white, black: Army
    public let hook, prologue, epilogue, nextLine: String
    public let refs, themes3D: [String]
    public let cards: [StoryCard]
    public let reflection: Reflection
    public let puzzle: Problem

    public func army(_ color: Side) -> Army { color == .white ? white : black }

    /// The caller checks local assets before advertising a playable 3D theme.
    public func availableTheme(preferred: String?, complete: Set<String>) -> String? {
        let choices = themes3D.filter(complete.contains)
        if let preferred, choices.contains(preferred) { return preferred }
        return choices.first
    }
}

public enum CatalogError: Error, Equatable, Sendable {
    case resourceMissing
    case invalid(String)
}

public struct Chronicle: Codable, Sendable {
    public let schemaVersion, revision: Int
    public let locale: String
    public let eras: [Era]
    public let chapters: [Chapter]
    public let paths: [ReadingPath]
    public let sources: [Reference]

    public static func polish() throws -> Self {
        guard let url = Bundle.module.url(forResource: "kronika.pl", withExtension: "json")
        else { throw CatalogError.resourceMissing }
        return try decode(Data(contentsOf: url))
    }

    public static func decode(_ data: Data) throws -> Self {
        let result = try JSONDecoder().decode(Self.self, from: data)
        try result.validate()
        return result
    }

    public func chapter(_ id: String) -> Chapter? { chapters.first { $0.id == id } }
    public func card(_ id: String) -> StoryCard? {
        for chapter in chapters {
            if let found = chapter.cards.first(where: { $0.id == id }) { return found }
        }
        return nil
    }
    public func references(_ ids: [String]) -> [Reference] {
        ids.compactMap { id in sources.first { $0.id == id } }
    }

    /// Catalogue shipped with the app. No external data or network requests.
    public func validate() throws {
        func unique(_ ids: [String]) -> Bool {
            !ids.contains("") && Set(ids).count == ids.count
        }
        let cardIDs = chapters.flatMap { $0.cards.map(\.id) }
        let srcIDs = Set(sources.map(\.id))
        func refsOK(_ ids: [String]) -> Bool {
            !ids.isEmpty && unique(ids) && Set(ids).isSubset(of: srcIDs)
        }
        guard schemaVersion == 1, revision > 0, ["pl", "en", "nl", "de"].contains(locale),
              !eras.isEmpty, !chapters.isEmpty, unique(chapters.map(\.id)),
              unique(eras.map(\.id)), unique(paths.map(\.id)), unique(cardIDs),
              unique(chapters.flatMap { [$0.white.id, $0.black.id] }),
              unique(chapters.flatMap(\.themes3D)), unique(sources.map(\.id)),
              Set(eras.map(\.id)) == Set(chapters.map(\.eraID)),
              sources.allSatisfy({ $0.url.scheme == "https" && $0.url.host != nil }),
              paths.allSatisfy({ !$0.cards.isEmpty && unique($0.cards) && Set($0.cards).isSubset(of: Set(cardIDs)) })
        else { throw CatalogError.invalid("catalog") }
        for chapter in chapters {
            let cards = chapter.cards
            guard !cards.isEmpty, refsOK(chapter.refs), refsOK(chapter.reflection.refs),
                  cards.allSatisfy({ refsOK($0.refs) && !$0.triggers.isEmpty && !$0.body.isEmpty }),
                  cards.contains(where: { $0.id == chapter.puzzle.cardID }),
                  !chapter.ruler.isEmpty, !chapter.prologue.isEmpty, !chapter.epilogue.isEmpty,
                  chapter.white.name != chapter.black.name
            else { throw CatalogError.invalid(chapter.id) }
            try chapter.puzzle.validate()
        }
    }
}
