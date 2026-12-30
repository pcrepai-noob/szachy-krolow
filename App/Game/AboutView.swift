import GameFlow
import SwiftUI

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("app.title")
                        .font(.system(.title, design: .serif, weight: .bold))
                        .accessibilityAddTraits(.isHeader)

                    Text(LocalizedStringKey(AboutInfo.licenseKey))

                    Link(LocalizedStringKey(AboutInfo.sourceKey), destination: AboutInfo.sourceURL)

                    VStack(alignment: .leading, spacing: 12) {
                        Text(LocalizedStringKey(AboutInfo.engineKey))
                        Link(LocalizedStringKey(AboutInfo.engineWebsiteKey), destination: AboutInfo.engineURL)
                    }

                    Text(LocalizedStringKey(AboutInfo.assetsKey))
                        .foregroundStyle(.secondary)
                }
                .padding(24)
                .frame(maxWidth: 520, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(GameStyle.parchment)
            .foregroundStyle(GameStyle.ink)
            .navigationTitle(LocalizedStringKey(AboutInfo.titleKey))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(LocalizedStringKey(AboutInfo.closeKey)) { dismiss() }
                }
            }
        }
    }
}
