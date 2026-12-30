import Foundation
import ChronicleKit

/// SwiftUI labels read the game locale from the environment. Strings built
/// outside SwiftUI (names, messages and accessibility) use the same language.
enum L {
    static var language: String {
        let value = UserDefaults.standard.string(forKey: "game.language") ?? "pl"
        return ["pl", "en", "nl", "de"].contains(value) ? value : "pl"
    }

    private static func resources(_ language: String) -> Bundle {
        Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
    }

    static func book() throws -> Chronicle {
        let locale = language
        let bundle = resources(locale)
        return try Chronicle.polish().localized(locale) {
            bundle.localizedString(forKey: $0, value: nil, table: nil)
        }
    }

    static func text(_ key: String) -> String {
        resources(language).localizedString(forKey: key, value: nil, table: nil)
    }
}
