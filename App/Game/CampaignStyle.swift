import ChessCore
import ChronicleKit
import GameFlow
import SwiftUI

struct CampaignCaption: View {
    let text: String

    var body: some View {
        Text(verbatim: text.uppercased())
            .font(.caption2.weight(.bold)).tracking(2.6)
            .foregroundStyle(Royal.brass)
    }
}

struct CampaignHero: View {
    let id: String?
    let width: CGFloat
    let top: CGFloat
    let caption: String
    let title: String
    var subtitle: String? = nil
    let back: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var size = 41.0

    var body: some View {
        VStack(spacing: 7) {
            CampaignCaption(text: caption)
            Text(verbatim: title)
                .font(.system(size: size, weight: .semibold, design: .serif))
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(verbatim: subtitle).font(.body).lineSpacing(3)
                    .foregroundStyle(Royal.parchment.opacity(0.90))
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16)
        .padding(.top, width * (subtitle == nil ? 0.78 : 0.72))
        .frame(width: width)
        .background(alignment: .top) {
            RoyalCover(chapterID: id)
                .frame(width: width, height: width * 1.07)
                .clipped()
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.58),
                                             .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) {
            Button(action: back) { RoyalIcon(symbol: "chevron.left") }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Wstecz"))
                .padding(.top, top + 2).padding(.leading, 14)
        }
    }
}

struct CampaignStart: View {
    @Binding var difficulty: CampaignDifficulty
    let width: CGFloat
    let top: CGFloat
    let back: () -> Void
    let begin: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            CampaignHero(id: nil, width: width, top: top, caption: L.text("campaign.label"),
                         title: L.text("campaign.title"), subtitle: L.text("campaign.subtitle"), back: back)
            Spacer(minLength: 26)
            VStack(spacing: 10) {
                ForEach(CampaignDifficulty.allCases, id: \.self) { option in
                    let selected = option == difficulty
                    Button { difficulty = option } label: {
                        HStack(spacing: 12) {
                            Text(verbatim: option == .squire ? "♟︎" : option == .knight ? "♞" : "♚")
                                .font(.system(size: 30))
                                .frame(width: 32)
                                .foregroundStyle(selected ? Royal.brass : Royal.quiet.opacity(0.72))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: option.title)
                                    .font(.system(.title3, design: .serif, weight: .semibold))
                                Text(verbatim: L.text("campaign." + option.rawValue + ".detail"))
                                    .font(.subheadline).foregroundStyle(Royal.quiet)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14).padding(.vertical, 11)
                        .background(selected ? Color(red: 0.165, green: 0.157, blue: 0.125) : Royal.panel,
                                    in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(selected ? Royal.brass : .white.opacity(0.09), lineWidth: selected ? 1.5 : 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                Button("campaign.begin", action: begin).buttonStyle(RoyalButton()).padding(.top, 10)
            }
            .padding(.horizontal, 22)
        }
    }
}

struct CampaignRulers: View {
    let chapter: Chapter
    @Environment(\.dynamicTypeSize) private var typeSize
    private var ruler: String { L.text(chapter.ruler) }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            portrait(.white)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: ruler).font(.system(.headline, design: .serif, weight: .semibold))
                Text(verbatim: chapter.white.name).font(.footnote).foregroundStyle(Royal.quiet)
            }
            .frame(maxWidth: .infinity, alignment: typeSize.isAccessibilitySize ? .center : .leading)
            Text("campaign.versus").font(.footnote).foregroundStyle(Royal.quiet)
            portrait(.black)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [ruler, chapter.white.name, L.text("campaign.versus"),
                                             chapter.black.name].joined(separator: ", ")))
    }

    @ViewBuilder private func portrait(_ side: Side) -> some View {
        let piece = Piece(kind: .king, side: side)
        if let figure = FigureInfo.lookup(piece: piece, chapterID: chapter.id) {
            FigurePortrait(figure: figure, width: 46, height: 46 * 4 / 3)
                .frame(width: 46, height: 46, alignment: .top)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Royal.brass.opacity(0.65)))
        }
    }
}

struct CampaignSeal: View {
    let title: String
    let earned: Bool
    let large: Bool
    var puzzle = false

    var body: some View {
        let size: CGFloat = large ? 74 : 36
        let layout = large ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            ZStack {
                if earned {
                    Circle().fill(RadialGradient(colors: [Color(red: 0.82, green: 0.22, blue: 0.31),
                                                          Color(red: 0.55, green: 0.08, blue: 0.16)],
                                                  center: UnitPoint(x: 0.35, y: 0.3),
                                                  startRadius: 0, endRadius: size * 0.75))
                        .overlay(Circle().strokeBorder(Color(red: 0.43, green: 0.06, blue: 0.13), lineWidth: 2))
                } else {
                    Circle().strokeBorder(Royal.quiet.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [4, 5]))
                }
                CampaignEmblem(knight: puzzle)
                    .fill(earned ? Royal.parchment : Royal.quiet.opacity(0.60))
                    .frame(width: size * 0.53, height: size * 0.53)
            }
            .frame(width: size, height: size)
            Text(verbatim: title)
                .font(large ? .subheadline : .footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(earned ? Royal.parchment : Royal.quiet)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(earned ? Text("campaign.earned") : Text("campaign.unearned"))
    }
}

struct CampaignEmblem: Shape {
    var knight = false

    func path(in rect: CGRect) -> Path {
        var path = Path()
        if knight {
            path.move(to: CGPoint(x: 7, y: 21))
            path.addLine(to: CGPoint(x: 18, y: 21))
            path.addCurve(to: CGPoint(x: 11, y: 4), control1: CGPoint(x: 18, y: 15), control2: CGPoint(x: 18.5, y: 7))
            path.addLine(to: CGPoint(x: 10.4, y: 2))
            path.addLine(to: CGPoint(x: 8.4, y: 5))
            path.addQuadCurve(to: CGPoint(x: 4, y: 13), control: CGPoint(x: 5, y: 8))
            path.addLine(to: CGPoint(x: 6.5, y: 15))
            path.addLine(to: CGPoint(x: 9.5, y: 13.5))
            path.addQuadCurve(to: CGPoint(x: 12, y: 12), control: CGPoint(x: 11, y: 13.5))
            path.addCurve(to: CGPoint(x: 7, y: 21), control1: CGPoint(x: 12.2, y: 15), control2: CGPoint(x: 7.5, y: 16.5))
        } else {
            path.addLines([CGPoint(x: 3, y: 18), CGPoint(x: 3, y: 7), CGPoint(x: 8, y: 11),
                           CGPoint(x: 12, y: 4), CGPoint(x: 16, y: 11), CGPoint(x: 21, y: 7), CGPoint(x: 21, y: 18)])
        }
        path.closeSubpath()
        return path.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
    }
}
