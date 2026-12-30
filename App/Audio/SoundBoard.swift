import AVFoundation
import ChessCore
import GameFlow

@MainActor
final class SoundBoard {
    private static let directory = "sound/SzachyFX"
    private var players: [String: AVAudioPlayer] = [:]
    private var prepared = Set<String>()
    private var queue = SoundQueue()
    private var settings = SoundSettings.read()
    private var active = true
    private var interrupted = false
    private var inGame = false
    private var sessionReady = false
    private var audible: Bool { inGame && settings.enabled && active && !interrupted }
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private var bank = CueBank(manifest: nil) { _ in false }

    private func manifest(_ name: String) -> Data? {
        Bundle.main.url(forResource: name, withExtension: "json", subdirectory: Self.directory)
            .flatMap { try? Data(contentsOf: $0) }
    }

    #if DEBUG
    private var moveID = "start"
    private var role = "board"
    private static let journal: FileHandle? = {
        let url = URL.cachesDirectory.appending(path: "SzachyFX.log")
        try? Data().write(to: url)
        return try? FileHandle(forWritingTo: url)
    }()
    #endif

    func startGame(_ game: Game, chapterID: String?, player: Side?) {
        guard !inGame else { return }
        inGame = true
        bank = CueBank(manifest: manifest("manifest"), chapter: manifest(chapterID ?? "grunwald-1410")) {
            Self.url($0) != nil
        }
        let arena = GrunwaldLook.forChapter(chapterID ?? "grunwald-1410") == .oversized
        queue = SoundQueue(grunwald: arena, player: player, played: game.moves.count)
        settings = .read()
        play(queue.opening)
    }

    func refreshSettings() {
        settings = .read()
        if audible {
            if !settings.crowd { stopCrowd() }
            if settings.level(for: .ambienceWind) > 0 { play([.ambienceWind]) }
            else { for player in players.values where player.numberOfLoops < 0 { player.stop() } }
        }
        else { silence() }
    }

    func setActive(_ active: Bool) {
        self.active = active
        if active { refreshSettings() }
        else { silence() }
    }

    func interruption(_ began: Bool) {
        interrupted = began
        if began { silence() }
        else { play([.ambienceWind]) }
    }

    func routeChanged() {
        silence()
        players.removeAll()
        play([.ambienceWind])
    }

    func select(_ square: Square?, game: Game) {
        guard audible, let square else { return }
        let cues = queue.selection(square, in: game.position)
        guard !cues.isEmpty else { return }
        #if DEBUG
        moveID = "\(game.moves.count + 1)-\(square.algebraic)"
        role = game.position[square].map { String(describing: $0.kind) } ?? "board"
        #endif
        play(cues)
    }

    /// Keep the ply in the callback so a late frame cannot consume the next move's cues.
    func begin(_ move: Move, before: Position, ply: Int, instant: Bool = false) -> (MotionEvent) -> Void {
        guard audible, !Task.isCancelled else { return { _ in } }
        queue.begin(move, before: before, ply: ply)
        prepared.removeAll(keepingCapacity: true)
        #if DEBUG
        moveID = "\(ply)-\(move.uci)"
        role = before[move.from].map { String(describing: $0.kind) } ?? "board"
        #endif
        if instant {
            play(queue.instant(ply: ply))
            return { _ in }
        }
        for cue in queue.impacts where settings.level(for: cue) > 0 {
            guard prepareSession(), let track = bank.preview(cue),
                  let player = player(for: track.file), !player.isPlaying else { continue }
            player.currentTime = 0
            if player.prepareToPlay() { prepared.insert(track.file) }
        }
        return { [weak self] event in
            guard let self, self.audible, !Task.isCancelled else { return }
            self.play(self.queue.motion(event, ply: ply))
        }
    }

    func instant(_ game: Game, before: Position) {
        guard let move = game.moves.last else { return }
        _ = begin(move, before: before, ply: game.moves.count, instant: true)
        finish(game)
    }

    func finish(_ game: Game) {
        prepared.removeAll(keepingCapacity: true)
        guard audible, !Task.isCancelled else { queue.cancel(); return }
        let status = game.status
        if status != .ongoing {
            stopCrowd()
        }
        play(queue.finish(ply: game.moves.count, status: status, inCheck: game.position.isInCheck, at: now))
    }

    private func stopCrowd() {
        for name in ["cheer_crowd.m4a", "crowd_idle.m4a"] { players[name]?.stop() }
    }

    func cancelMove() {
        queue.cancel()
        prepared.removeAll(keepingCapacity: true)
        for player in players.values where player.numberOfLoops >= 0 { player.stop() }
    }

    func stopGame() {
        inGame = false
        queue.stop()
        silence()
        players.removeAll()
    }

    private func play(_ cues: [SoundCue]) {
        guard audible else { return }
        for cue in cues {
            let level = settings.level(for: cue)
            guard level > 0, prepareSession(), let track = bank.next(cue, at: now),
                  let player = player(for: track.file) else { continue }
            player.volume = track.gain * level
            if cue == .ambienceWind, player.isPlaying { continue }
            player.numberOfLoops = cue == .ambienceWind ? -1 : 0
            // A short murmur for a queen capture, never a permanent crowd loop.
            if prepared.remove(track.file) == nil {
                player.currentTime = cue == .crowdIdle ? max(0, player.duration - 3) : 0
            }
            guard player.play() else { continue }
            #if DEBUG
            let entry = "SzachyFX time=\(now) move=\(moveID) role=\(role) cue=\(cue.rawValue) file=\(track.file)"
            print(entry)
            try? Self.journal?.write(contentsOf: Data((entry + "\n").utf8))
            #endif
        }
    }

    private static func url(_ file: String) -> URL? {
        Bundle.main.url(forResource: file, withExtension: nil,
                        subdirectory: file.hasPrefix("sk_") ? directory : "sound")
    }

    private func player(for file: String) -> AVAudioPlayer? {
        if let player = players[file] { return player }
        if players.count >= 12 {
            guard let idle = players.first(where: { !$0.value.isPlaying && !prepared.contains($0.key) }) else { return nil }
            players[idle.key] = nil
        }
        guard let url = Self.url(file), let player = try? AVAudioPlayer(contentsOf: url) else { return nil }
        players[file] = player
        return player
    }

    private func silence() {
        queue.cancel()
        prepared.removeAll(keepingCapacity: true)
        for player in players.values { player.stop() }
        if sessionReady {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            sessionReady = false
        }
    }

    private func prepareSession() -> Bool {
        if sessionReady { return true }
        do {
            let session = AVAudioSession.sharedInstance()
            // Ambient already mixes with other audio and follows the silent switch.
            try session.setCategory(.ambient, mode: .default)
            try session.setActive(true)
            sessionReady = true
            return true
        } catch { return false }
    }
}
