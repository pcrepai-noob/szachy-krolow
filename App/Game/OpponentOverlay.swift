import ChessCore
import SwiftUI

/// Shared by the tactical board and both duel modes. A dashed boundary distinguishes
/// inspection from a playable move even in greyscale.
struct OpponentOverlay: View {
    let preview: OpponentPreview
    let square: Square
    let cell: CGFloat
    static let tint = Color(red: 0.39, green: 0.91, blue: 1.0)

    var body: some View {
        let w = max(1.6, cell * 0.055)
        let ink = Color.black.opacity(0.82)
        if square == preview.origin {
            Rectangle().fill(Self.tint.opacity(0.21))
                .overlay(Rectangle().strokeBorder(ink, lineWidth: w * 1.8))
                .overlay(Rectangle().inset(by: w * 0.4).stroke(Self.tint, lineWidth: w))
        } else if preview.targets.contains(square) {
            let capture = preview.captures.contains(square)
            let d = cell * (capture ? 0.84 : 0.38)
            let dash = CGFloat.pi * d / (capture ? 12 : 6)
            Circle()
                .stroke(ink, lineWidth: w * 1.9)
                .overlay(Circle().stroke(Self.tint, style: StrokeStyle(
                    lineWidth: w, dash: [dash * 0.66, dash * 0.34])))
                .frame(width: d, height: d)
        }
    }
}

struct OpponentCaption: View {
    let preview: OpponentPreview
    private var message: String {
        if preview.mustResolveCheck { return L.text("Szach · Najpierw obroń króla") }
        let name = L.text("Podgląd") + " · " + preview.origin.algebraic
        if preview.targets.isEmpty { return name + " · " + L.text("Brak ruchów") }
        return name + " · \(L.text("Pola")) \(preview.targets.count) · \(L.text("Bicia")) \(preview.captures.count)"
    }

    var body: some View {
        Text(verbatim: message)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(OpponentOverlay.tint)
            .minimumScaleFactor(0.78)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Royal.night.opacity(0.93), in: Capsule())
            .accessibilityAddTraits(.updatesFrequently)
            .allowsHitTesting(false)
    }
}

extension OpponentPreview {
    func markerName(on square: Square) -> String {
        if origin == square { return L.text("Podgląd figury przeciwnika") }
        if captures.contains(square) { return L.text("Możliwe bicie przeciwnika") }
        if targets.contains(square) { return L.text("Możliwy ruch przeciwnika") }
        return ""
    }
}
