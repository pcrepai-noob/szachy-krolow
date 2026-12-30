import StockfishKit
import SwiftUI

@main
struct SzachyKrolowApp: App {
    @AppStorage("game.language") private var language = "pl"
    private let engine = Engine(netsDirectory: Bundle.main.resourceURL!.appending(path: "nets"))

    #if DEBUG
    private static let previewDefaults = UserDefaults(suiteName: "campaign.preview." + UUID().uuidString)!
    #endif

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if let preview = CampaignView(preview: engine) {
                    preview.defaultAppStorage(Self.previewDefaults)
                        .task { SimulatorPreview.ready() }
                } else {
                    StartView(engine: engine)
                }
                #else
                StartView(engine: engine)
                #endif
            }
            .environment(\.locale, Locale(identifier: language))
            .tint(Royal.brass)
            .preferredColorScheme(.dark)
        }
    }
}

enum GameStyle {
    static let parchment = Color(red: 0.96, green: 0.94, blue: 0.89)
    static let ink = Color(red: 0.18, green: 0.13, blue: 0.10)
    static let royal = Color(red: 0.43, green: 0.14, blue: 0.16)
}
