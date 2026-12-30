import ChronicleKit
import SwiftUI

struct CampaignMap: View {
    let chapters: [Chapter]
    let won: Int
    @Binding var selected: Int
    let resumedID: String?
    let width: CGFloat
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1

    private struct Marker {
        let point: CGPoint
        let dx, dy: CGFloat
        let anchor: UnitPoint

        init(_ latitude: CGFloat, _ longitude: CGFloat, _ dx: CGFloat, _ dy: CGFloat, _ anchor: UnitPoint) {
            point = CampaignMap.project(latitude, longitude)
            self.dx = dx
            self.dy = dy
            self.anchor = anchor
        }
    }

    // Projection and label offsets on the approved 402 × 300 map. The book supplies the route order.
    private static let locations: [String: Marker] = [
        "cedynia-972": Marker(52.88, 14.2, 18, 0, .leading),
        "niemcza-1017": Marker(50.72, 16.84, -17, 11, .trailing),
        "krakow-1345": Marker(50.06, 19.94, 22, 12, .leading),
        "grunwald-1410": Marker(53.48, 20.09, 20, -1, .leading),
        "orsza-1514": Marker(54.5, 30.42, 2, -25, .center),
        "wieden-1683": Marker(48.21, 16.37, 20, 2, .leading)
    ]

    nonisolated private static func project(_ latitude: CGFloat, _ longitude: CGFloat) -> CGPoint {
        CGPoint(x: (longitude - 12.75) * 0.62 * 31.6 + 2, y: (56.05 - latitude) * 31.6)
    }

    private static func curve(_ coordinates: [(CGFloat, CGFloat)]) -> Path {
        let points = coordinates.map { project($0.0, $0.1) }
        var path = Path()
        path.move(to: points[0])
        for i in 0..<(points.count - 1) {
            let a = points[max(0, i - 1)], b = points[i]
            let c = points[i + 1], d = points[min(points.count - 1, i + 2)]
            path.addCurve(to: c,
                          control1: CGPoint(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6),
                          control2: CGPoint(x: c.x - (d.x - b.x) / 6, y: c.y - (d.y - b.y) / 6))
        }
        return path
    }

    private static let rivers: [(Path, CGFloat)] = [
        (curve([ // wisla
            (49.6, 18.9), (50.06, 19.94), (50.68, 21.75), (51.5, 21.75), (52.23, 21.01),
            (52.55, 19.7), (53.01, 18.6), (53.13, 18.1), (53.48, 18.75), (54.35, 18.95)
        ]), 2),
        (curve([ // odra
            (49.65, 17.6), (49.85, 18.3), (50.67, 17.92), (51.11, 17.03), (51.66, 16.08),
            (51.9, 15.5), (52.35, 14.55), (52.85, 14.15), (53.43, 14.6), (53.85, 14.35)
        ]), 1.8),
        (curve([ // dunaj
            (48.75, 12.7), (48.57, 13.46), (48.3, 14.3), (48.4, 15.6), (48.23, 16.4), (48.14, 17.1),
            (47.75, 17.8), (47.8, 18.74), (47.3, 19.0), (46.6, 18.9)
        ]), 2.2),
        (curve([ // dniepr
            (54.85, 32.6), (54.5, 30.42), (53.9, 30.34), (53.1, 30.05), (52.2, 30.5), (51.2, 30.6),
            (50.45, 30.55), (49.7, 31.6), (49.2, 32.6)
        ]), 2.2),
        (curve([ // niemen
            (53.5, 26.6), (53.68, 23.83), (54.4, 24.05), (54.9, 23.9), (55.1, 22.5), (55.32, 21.25)
        ]), 1.3),
        (curve([ // bug
            (49.9, 24.9), (50.8, 24.05), (51.9, 23.6), (52.4, 22.7), (52.5, 21.1)
        ]), 1.2),
        (curve([ // warta
            (50.8, 19.1), (51.7, 18.7), (52.25, 17.5), (52.41, 16.93), (52.7, 15.6), (52.6, 14.62)
        ]), 1.1),
    ]
    private static let coast = curve([
        (54.4, 12.3), (54.3, 13.4), (53.93, 14.2), (54.18, 15.57), (54.59, 16.85), (54.83, 18.2),
        (54.5, 18.55), (54.36, 18.85), (54.38, 19.45), (54.95, 19.95), (55.3, 20.9), (55.75, 21.1),
        (56.4, 21.0)
    ])

    var body: some View {
        let scale = width / 402 * max(1, textScale)
        ScrollView(.horizontal) {
            ZStack(alignment: .topLeading) {
                geography
                route
                ForEach(chapters.indices, id: \.self) { i in
                    if let marker = Self.locations[chapters[i].id] {
                        markerButton(i, scale: scale)
                            .position(x: marker.point.x * scale, y: marker.point.y * scale)
                    }
                }
            }
            .frame(width: 402 * scale, height: 300 * scale)
            .clipped()
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .frame(height: 300 * scale)
    }

    private var geography: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 402, y: size.height / 300)
            context.fill(Path(CGRect(x: 0, y: 0, width: 402, height: 300)), with: .color(Color(mapRGB: 0x14202a)))
            var sea = Self.coast
            sea.addLine(to: CGPoint(x: 164, y: -20))
            sea.addLine(to: CGPoint(x: -20, y: -20))
            sea.addLine(to: CGPoint(x: -20, y: 60))
            sea.closeSubpath()
            context.fill(sea, with: .color(Color(mapRGB: 0x0a141b)))
            context.stroke(sea, with: .color(Color(mapRGB: 0x6f8791)), lineWidth: 1)
            for (river, width) in Self.rivers {
                context.stroke(river, with: .color(Color(mapRGB: 0x4d6a78)),
                               style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
        }
        .mask(EllipticalGradient(stops: [.init(color: .black, location: 0.55), .init(color: .clear, location: 1)],
                                 endRadiusFraction: 0.62))
        .accessibilityHidden(true)
    }

    private var route: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 402, y: size.height / 300)
            let sea = Text(verbatim: L.text("campaign.sea"))
                .font(.system(size: 10, weight: .semibold)).tracking(2.4).foregroundColor(Color(mapRGB: 0x7593a1))
            context.draw(sea, at: CGPoint(x: 70, y: 22), anchor: .leading)
            for i in chapters.indices.dropLast() {
                guard let a = Self.locations[chapters[i].id]?.point,
                      let b = Self.locations[chapters[i+1].id]?.point else { continue }
                let mid = CGPoint(x: (a.x + b.x) / 2 + (b.y - a.y) * 0.16,
                                  y: (a.y + b.y) / 2 - (b.x - a.x) * 0.16)
                var path = Path()
                path.move(to: a)
                path.addQuadCurve(to: b, control: mid)
                let reached = i < won
                context.stroke(path, with: .color(reached ? Royal.brass : Color(mapRGB: 0x6c6a5d)),
                               style: StrokeStyle(lineWidth: reached ? 2.4 : 1.6, lineCap: .round,
                                                  dash: reached ? [] : [1, 6]))
            }
            for i in chapters.indices {
                guard let marker = Self.locations[chapters[i].id] else { continue }
                let label = Text(verbatim: chapters[i].place)
                    .font(.system(size: i <= won ? 14.5 : 13, weight: .semibold, design: .serif))
                    .foregroundColor(i <= won ? Royal.parchment : Color(mapRGB: 0xa0a59f))
                let x = marker.point.x + (i == won && marker.anchor == .leading ? max(25, marker.dx) : marker.dx)
                let y = marker.point.y + (i == won && marker.anchor != .leading ? marker.dy * 1.5 : marker.dy)
                context.draw(label, at: CGPoint(x: x, y: y), anchor: marker.anchor)
            }
        }
        .accessibilityHidden(true)
    }

    private func markerButton(_ index: Int, scale: CGFloat) -> some View {
        let chapter = chapters[index]
        let current = index == won, wonAlready = index < won
        let size = (current ? 34 : 26) * scale
        let target = max(44, 44 * scale)
        let state = wonAlready ? "campaign.won" : current ? "campaign.current" : "campaign.closed"
        return Button { selected = index } label: {
            ZStack {
                if current || selected == index {
                    let diameter = (current ? 44 : 33) * scale
                    Circle().stroke(Royal.brass.opacity(current ? 0.45 : 0.8), lineWidth: 1.5)
                        .frame(width: diameter, height: diameter)
                }
                Circle()
                    .fill(wonAlready ? Color(mapRGB: 0xa61c33) : current ? Royal.brass : Color(mapRGB: 0x1a2831))
                    .overlay(Circle().stroke(index <= won ? Color(mapRGB: 0xf2d49e) : Color(mapRGB: 0x77796f),
                                             lineWidth: 1.6 * scale))
                    .frame(width: size, height: size)
                if current {
                    CampaignEmblem().fill(Royal.night).frame(width: 22 * scale, height: 22 * scale)
                } else {
                    Image(systemName: wonAlready ? "checkmark" : "lock.fill")
                        .font(.system(size: 13 * scale, weight: .bold))
                        .foregroundStyle(wonAlready ? Royal.parchment : Color(mapRGB: 0xa9ab9f))
                }
            }
            .frame(width: target, height: target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(chapter.place), \(chapter.year)"))
        .accessibilityValue(Text(verbatim: L.text(state) + (chapter.id == resumedID ? ", " + L.text("campaign.resume") : "")))
        .accessibilityAddTraits(selected == index ? .isSelected : [])
        .accessibilitySortPriority(Double(chapters.count - index))
    }
}

private extension Color {
    init(mapRGB rgb: Int) {
        self.init(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}
