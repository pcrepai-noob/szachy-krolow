import ChessCore
import GameFlow
import SwiftUI

struct TimeControlMenu: View {
    private static let key = "match.time"
    @AppStorage(Self.key) private var data = Data()
    @State private var choosing = false
    @State private var minutes = 0
    @State private var increment = 0
    @State private var limit = 0

    static var selected: TimeControl {
        #if DEBUG
        if let n = ProcessInfo.processInfo.arguments.firstIndex(of: "-testMoveLimit"),
           let value = Int(ProcessInfo.processInfo.arguments.dropFirst(n + 1).first ?? "") {
            return TimeControl(moveLimit: value)
        }
        #endif
        return selection(from: UserDefaults.standard.data(forKey: key))
    }

    private static func selection(from data: Data?) -> TimeControl {
        guard let data, let control = try? JSONDecoder().decode(TimeControl.self, from: data),
              control.valid else { return .unlimited }
        return control
    }

    private func title(_ c: TimeControl) -> Text {
        if c == .unlimited { return Text("Bez limitu") }
        var parts = [String]()
        if c.seconds > 0 {
            parts.append("\(c.seconds / 60) min" + (c.increment > 0 ? " + \(c.increment) s" : ""))
        }
        if c.moveLimit > 0 { parts.append("\(c.moveLimit) s " + L.text("na ruch")) }
        return Text(verbatim: parts.joined(separator: " · "))
    }

    private func choose(_ control: TimeControl) {
        if let encoded = try? JSONEncoder().encode(control) { data = encoded }
        choosing = false
    }

    private func presets(_ name: LocalizedStringKey, _ choices: [(Int, Int)]) -> some View {
        Section(name) {
            HStack(spacing: 5) {
                ForEach(choices.indices, id: \.self) { i in
                    let (minutes, extra) = choices[i]
                    let c = TimeControl(seconds: minutes * 60, increment: extra)
                    Button { choose(c) } label: {
                        Text(verbatim: extra == 0 ? "\(minutes) min" : "\(minutes) + \(extra)")
                            .font(.subheadline.monospacedDigit().weight(.medium))
                            .lineLimit(1).minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(c == Self.selected ? Royal.night : Royal.parchment)
                            .background(c == Self.selected ? Royal.brass : Royal.panel, in: RoundedRectangle(cornerRadius: 9))
                    }.buttonStyle(.plain)
                }
            }.listRowInsets(EdgeInsets())
        }
    }

    var body: some View {
        Button {
            let current = Self.selected
            minutes = current.seconds / 60
            increment = current.increment
            limit = current.moveLimit
            choosing = true
        } label: {
            HStack {
                Label("Zegar", systemImage: "timer")
                Spacer()
                title(Self.selection(from: data))
                    .monospacedDigit().foregroundStyle(Royal.brass)
                Image(systemName: "chevron.down").font(.caption)
            }
            .font(.subheadline.weight(.medium)).padding(.horizontal, 14)
            .frame(minHeight: 46).background(Royal.panel, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $choosing) {
            NavigationStack {
                Form {
                    Button("Bez limitu") { choose(.unlimited) }
                    presets("Bullet", [(1,0),(1,1),(2,1)])
                    presets("Blitz", [(3,0),(3,2),(5,0),(5,5)])
                    presets("Rapid", [(10,0),(10,5),(15,10),(30,0)])
                    Section {
                        HStack {
                            ForEach([10,30,60], id: \.self) { seconds in
                                Button { choose(TimeControl(moveLimit: seconds)) } label: {
                                    Text(verbatim: "\(seconds) s").frame(maxWidth: .infinity, minHeight: 44)
                                }.buttonStyle(.borderless)
                            }
                        }
                    } header: { Text("Limit na ruch") } footer: {
                        Text("3 + 2 oznacza 3 minuty na gracza i 2 sekundy po każdym ruchu. Limit na ruch odlicza się od nowa w każdej turze.")
                    }
                    Section("Własne ustawienia") {
                        Stepper(value: $minutes, in: 0...180) { LabeledContent("Czas na gracza", value: "\(minutes) min") }
                        Stepper(value: $increment, in: 0...120) {
                            LabeledContent("Dodatek po ruchu", value: "\(minutes == 0 ? 0 : increment) s")
                        }.disabled(minutes == 0)
                        Stepper(value: $limit, in: 0...600) { LabeledContent("Limit na ruch", value: "\(limit) s") }
                        Text("Zero wyłącza dany limit. Podczas animacji i przekazywania telefonu oba zegary stoją.")
                            .font(.footnote).foregroundStyle(Royal.quiet)
                        Button("Zastosuj") { choose(TimeControl(seconds: minutes * 60, increment: increment, moveLimit: limit)) }
                    }
                }
                .scrollContentBackground(.hidden).background(Royal.night)
                .navigationTitle("Zegar").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Anuluj") { choosing = false } }
            }
        }
    }
}

struct ClockPanel: View {
    let clock: MatchClock
    let side: Side
    private func display(_ time: Double) -> String {
        if time < 10 { return String(format: "%.1f", ceil(time * 10) / 10) }
        let seconds = Int(ceil(time))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    var body: some View {
        let active = clock.active == side
        let combined = clock.control.seconds > 0 && clock.control.moveLimit > 0
        TimelineView(.animation(minimumInterval: 0.1, paused: !active)) { _ in
            let time = clock.remaining(side)
            HStack(spacing: 5) {
                Circle().fill(side == .white ? Color.white : Color.black)
                    .overlay(Circle().stroke(Color.gray)).frame(width: 9, height: 9)
                VStack(spacing: 0) {
                    Text(verbatim: display(combined ? clock.bank(side) : time))
                        .font(.system(.headline, design: .monospaced))
                    if combined {
                        Text(verbatim: "↳ " + display(time)).font(.caption.monospacedDigit())
                    }
                }
            }
            .lineLimit(1).fixedSize().padding(.horizontal, 7).frame(minHeight: 36)
            .foregroundStyle(active ? Royal.night : Royal.parchment)
            .background(active ? (time < 10 ? Color.orange : Royal.brass) : Royal.panel,
                        in: RoundedRectangle(cornerRadius: 9))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(side == .white ? Text("Białe") : Text("Czarne"))
            .accessibilityValue(Text(verbatim: display(time)))
        }
    }
}
