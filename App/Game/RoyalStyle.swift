import SwiftUI
import ChessCore

@MainActor
enum Royal {
    static let night = Color(red: 0.036, green: 0.066, blue: 0.084)
    static let panel = Color(red: 0.083, green: 0.114, blue: 0.13)
    static let parchment = Color(red: 0.977, green: 0.936, blue: 0.847)
    static let brass = Color(red: 0.878, green: 0.724, blue: 0.474)
    static let quiet = Color(red: 0.73, green: 0.77, blue: 0.77)
    static let gilt = LinearGradient(colors: [Color(red: 0.97, green: 0.84, blue: 0.62), brass,
                                               Color(red: 0.78, green: 0.585, blue: 0.31)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)
    static func uniform(_ side: Side) -> Color {
        side == .white ? Color(red: 0.65, green: 0.11, blue: 0.20) : Color(red: 0.095, green: 0.21, blue: 0.40)
    }

    static func faction(_ side: Side) -> LocalizedStringKey {
        side == .white ? "figures.poland" : "figures.teutonicOrder"
    }
}

struct RoyalCover: View {
    var chapterID: String? = nil
    private var preview: UIImage? {
        guard let chapterID, chapterID != "grunwald-1410" else { return Self.image }
        guard let url = Bundle.main.url(forResource: "preview", withExtension: "jpg",
                                        subdirectory: "scene/themes/" + chapterID) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
    private static let image: UIImage? = {
        guard let url = Bundle.main.url(forResource: "grunwald", withExtension: "png",
                                        subdirectory: "scene/royal") else { return nil }
        return UIImage(contentsOfFile: url.path)
    }()

    var body: some View {
        Group {
            if let image = preview {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Royal.panel
            }
        }
        .accessibilityHidden(true)
    }
}

struct RoyalMedallion: View {
    let piece: Piece
    let size: CGFloat
    var chapterID: String? = nil

    var body: some View {
        Group {
            if let figure = FigureInfo.lookup(piece: piece, chapterID: chapterID) {
                FigurePortrait(figure: figure, width: size, height: size * 4 / 3)
            } else {
                Image(systemName: "crown.fill").foregroundStyle(Royal.brass)
            }
        }
        .frame(width: size, height: size)
        .background(Royal.panel)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Royal.brass.opacity(0.65), lineWidth: 1))
        .accessibilityHidden(true)
    }
}

struct RoyalIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Royal.parchment)
            .frame(width: 44, height: 44)
            .background(Royal.night.opacity(0.62), in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.22)))
    }
}

struct RoyalButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.title3, design: .serif, weight: .semibold))
            .foregroundStyle(Royal.night)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Royal.gilt, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Royal.night.opacity(0.28)).padding(4))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
