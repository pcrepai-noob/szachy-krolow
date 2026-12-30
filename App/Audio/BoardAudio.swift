import AVFoundation
import Combine
import GameFlow
import SwiftUI

/// Owned by the match screen so changing the board renderer keeps the same session.
struct BoardAudio: ViewModifier {
    let sound: SoundBoard
    @AppStorage(SoundSettings.enabledKey) private var enabled = true
    @AppStorage(SoundSettings.crowdKey) private var crowd = false
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .onChange(of: enabled) { sound.refreshSettings() }
            .onChange(of: crowd) { sound.refreshSettings() }
            .onChange(of: phase, initial: true) { _, value in sound.setActive(value == .active) }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
                .receive(on: DispatchQueue.main)) { note in
                guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
                sound.interruption(type == .began)
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
                .receive(on: DispatchQueue.main)) { note in
                guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: raw),
                      reason == .oldDeviceUnavailable || reason == .newDeviceAvailable else { return }
                sound.routeChanged()
            }
            .onDisappear { sound.stopGame() }
    }
}
