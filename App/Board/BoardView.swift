import ChessCore
import ChronicleKit
import GameFlow
import RealityKit
import SwiftUI

struct SkipMotionButton: View {
    let cinematic: CinematicDirector

    var body: some View {
        if let run = cinematic.playback {
            Button("pace.skip") { run.finish(.skip) }
                .id(run.id)
                .font(.headline)
                .foregroundStyle(Royal.parchment)
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .padding(.horizontal, 6)
                .background(Royal.night, in: Capsule())
                .accessibilityLabel(Text("pace.skip.label"))
                .padding(8)
        }
    }
}

struct BoardView: View {
    let vm: any BoardPresentation
    let cinematic: CinematicDirector
    let sound: SoundBoard
    @Binding var tactical: Bool
    let recenter: Int
    let chapter: Chapter?
    let onFailure: () -> Void
    let onTap: (Square?) -> Void
    let onReady: () -> Void
    var trialLook: GrunwaldLook? = nil
    var animateTrial = false
    private var allowsMotion: Bool { trialLook == nil || animateTrial }
    private var look: GrunwaldLook { trialLook ?? Self.playerLook(for: chapter?.id) }

    static func playerLook(for chapterID: String?) -> GrunwaldLook {
        GrunwaldLook.forChapter(chapterID ?? "grunwald-1410")
    }
    @AppStorage("battlefieldTheme") private var battlefieldTheme = ""
    @AppStorage("arenaAngled") private var angled = false
    @AppStorage("arenaFigures") private var preferredFigures = ArenaFigures.initial
    @AppStorage("arenaModelScale") private var modelScale = ArenaPair.defaultModelScale
    @AppStorage("arenaSymbolWidth") private var symbolWidth = ArenaPair.defaultSymbolWidth
    @AppStorage("arenaModelTransparency") private var modelTransparency = 0.0
    @AppStorage("arenaSymbolTransparency") private var symbolTransparency = 0.0
    // SceneEvents and onMoveApplied outlive a SwiftUI view value. Keep their
    // shared selection current even after the angle menu recreates that value.
    @State private var figures = ArenaFigures.initial
    @State private var movingFrom: Position?
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var scene = BoardScene()
    @State private var sceneUpdates: EventSubscription?
    @State private var isReady = false
    @State private var waitingForFrame = false
    /// A slow scene load must not signal readiness after the board leaves the screen.
    @State private var isGone = false
    @State private var loadFailed = false
    @State private var viewSize: CGSize = .zero
    @State private var orbit: OrbitCamera?
    @State private var flight: OrbitCamera.Flight?
    @State private var framing: Float = 0
    @State private var gestureStart: OrbitCamera?
    @State private var pinchStart: OrbitCamera?
    @State private var pinchTarget: SIMD3<Float>?
    @GestureState private var isPinching = false
    @State private var ignoringDrag = false
    @State private var ignoringPinch = false
    @State private var fogCamera = FogCamera(matrix_identity_float4x4)
    #if DEBUG
    @State private var trialFrames = 0
    @State private var fps = BattlefieldFPS()
    @State private var demoWalk: Task<Void, Never>?
    #endif

    var body: some View {
        RealityView { content in
            content.camera = .virtual
            do {
                let all = BattlefieldEnvironment.themes
                let theme: BattlefieldTheme?
                if look == .oversized, (chapter?.id ?? "grunwald-1410") == "grunwald-1410" {
                    // The landscape, sky and reflections share the same light.
                    theme = all.first { $0.id == "grunwald-choragwie" }
                } else if let chapter {
                    let chosen = chapter.availableTheme(preferred: battlefieldTheme, complete: Set(all.map(\.id)))
                    theme = all.first { $0.id == chosen }
                } else {
                    theme = BattlefieldTheme.selected(id: battlefieldTheme, in: all.filter { $0.id.hasPrefix("grunwald-") })
                }
                guard let theme else { throw CocoaError(.fileNoSuchFile) }
                let environment = try await scene.build(position: vm.game.position, human: vm.human,
                                                        theme: theme, chapterID: chapter?.id ?? "grunwald-1410",
                                                        look: look, fixed: !allowsMotion)
                try Task.checkCancellation()
                guard !isGone else { return }
                content.environment = .skybox(environment)
                if look == .oversized { content.renderingEffects.antialiasing = .multisample4X }
                var start = home(for: vm.human)
                #if DEBUG
                // Dev only: -orbit "yaw,pitch,distance[,focusX,focusZ]" (radians, scene units) to preview a view.
                if trialLook == nil, let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-orbit"),
                   index + 1 < ProcessInfo.processInfo.arguments.count {
                    let v = ProcessInfo.processInfo.arguments[index + 1].split(separator: ",").compactMap { Float($0) }
                    if v.count >= 3 { start = OrbitCamera(yaw: v[0], pitch: v[1], distance: v[2], look: look) }
                    if v.count == 5 { start.focus = [v[3], 0, v[4]] }  // "yaw,pitch,distance,focusX,focusZ"
                }
                #endif
                orbit = start
                applyCamera(start)
                if let camera = sceneCamera { cinematic.attach(camera: camera, fogCamera: fogCamera) }
                fogCamera.tint = scene.theme?.fog.color ?? [0.60, 0.65, 0.66]
                #if DEBUG
                let postProcess = !ProcessInfo.processInfo.arguments.contains("-noFog")
                #else
                let postProcess = true
                #endif
                let firstFrame: ArenaFrameProbe?
                if look == .oversized && postProcess {
                    let position = vm.game.position
                    let pair = visiblePair
                    firstFrame = ArenaFrameProbe(points: (0..<64).map { index in
                        let square = Square(file: index % 8, rank: index / 8)!
                        var point = GrunwaldMotion.world(square)
                        if let piece = position[square] {
                            point += pair?.modelOffset ?? .zero
                            point.y = OversizedPiece.size(piece.kind, side: piece.side).y * (pair?.modelScale ?? 1) * 0.68
                        }
                        return point
                    })
                } else { firstFrame = nil }
                let fog = BattlefieldFog(camera: fogCamera, strength: look == .oversized ? 0 : scene.theme?.fog.strength ?? 1,
                                         groundY: scene.theme?.groundY ?? -0.03, firstFrame: firstFrame)
                if postProcess { content.renderingEffects.customPostProcessing = .effect(fog) }
                content.add(scene.root)
                // The board is being built on screen, so the app is in the foreground; scenePhase read
                // inside this async closure can still be stale (.inactive) and would freeze all motion.
                scene.setMotionEnabled(allowsMotion && !reducedMotion)
                cinematic.setMotionEnabled(!reducedMotion)
                sceneUpdates = content.subscribe(to: SceneEvents.Update.self) { [weak scene] event in
                    guard scene?.root.isEnabled == true else { return }
                    if waitingForFrame, !isGone, firstFrame?.ready == true {
                        waitingForFrame = false
                        isReady = true
                        onReady()
                    }
                    if var step = flight {
                        if cinematic.isControllingCamera || isGone || !allowsMotion {
                            flight = nil
                        } else {
                            step.elapsed += event.deltaTime
                            flight = step.finished ? nil : step
                            applyCamera(step.current)
                        }
                    }
                    cinematic.update(deltaTime: event.deltaTime)
                    scene?.update(deltaTime: event.deltaTime)
                    #if DEBUG
                    if scenePhase == .active { fps.frame() }
                    if firstFrame == nil, trialLook != nil, isReady, !isGone, trialFrames < 4 {
                        trialFrames += 1
                        if trialFrames == 4 { onReady() }
                    }
                    #endif
                }
                let chapterID = chapter?.id ?? "grunwald-1410"
                vm.onMoveApplied = { [weak scene, weak vm, cinematic, sound] move, before in
                    guard let scene, let vm else { return }
                    // The game has already committed the move, but the actor is still travelling.
                    movingFrom = before
                    defer { movingFrom = nil }
                    let instant = !scene.root.isEnabled || scene.suspended || UIAccessibility.isReduceMotionEnabled
                    let audio = sound.begin(move, before: before, ply: vm.game.moves.count,
                                            instant: !scene.root.isEnabled)
                    #if DEBUG
                    var options = PaceSettings.read().options(for: chapterID)
                    if ProcessInfo.processInfo.arguments.contains("-demoCapture") {
                        if options.pace != nil { options.pace = .cinematic }
                        options.fastPlay = false
                    }
                    #else
                    let options = PaceSettings.read().options(for: chapterID)
                    #endif
                    var skipped = false
                    if let pace = options.pace {
                        let end = await scene.present(move, before: before, ply: vm.game.moves.count - 1,
                                                      pace: pace, reduced: instant, cinematic: cinematic, audio: audio)
                        guard end != .cancel else { sound.cancelMove(); return }
                        skipped = end == .skip
                        if look == .oversized, let orbit, flight == nil { applyCamera(orbit) }
                    } else {
                        await scene.applyLegacy(move, before: before, fast: options.fastPlay,
                                                reducedMotion: instant,
                                                cinematic: options.duelCloseups && !instant ? cinematic : nil,
                                                audio: audio)
                    }
                    guard !Task.isCancelled else { sound.cancelMove(); return }
                    sound.finish(vm.game)
                    await scene.react(to: vm.game, cinematic: cinematic,
                                      reducedMotion: instant || skipped, grunwald: options.pace != nil)
                }
                guard !Task.isCancelled, !isGone else { return }
                if trialLook == nil, vm.game.moves.isEmpty {
                    await scene.react(to: vm.game, cinematic: cinematic, reducedMotion: reducedMotion)
                }
                guard !Task.isCancelled, !isGone else { return }
                if firstFrame != nil {
                    waitingForFrame = true
                } else {
                    isReady = true
                    if trialLook == nil { onReady() }
                }
                if trialLook != nil { return }
                #if DEBUG
                // Dev only: -autoTaps "x,y;x,y" in 0...1 view coordinates, 1.5 s apart.
                if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-autoTaps"),
                   index + 1 < ProcessInfo.processInfo.arguments.count {
                    let taps = ProcessInfo.processInfo.arguments[index + 1].split(separator: ";").compactMap { pair -> CGPoint? in
                        let v = pair.split(separator: ",").compactMap { Double($0) }
                        return v.count == 2 ? CGPoint(x: v[0], y: v[1]) : nil
                    }
                    Task { @MainActor in
                        for tap in taps {
                            try? await Task.sleep(for: .seconds(1.5))
                            handleTap(at: CGPoint(x: tap.x * viewSize.width, y: tap.y * viewSize.height))
                        }
                    }
                }
                if ProcessInfo.processInfo.arguments.contains("-demoWalk") {
                    demoWalk = Task { @MainActor in
                        // Dev only: white king e1→e2→e1, black king e8→e7→e8, forever.
                        var pos = vm.game.position
                        var ply = vm.game.moves.count
                        let moves = ["e1e2", "e8e7", "e2e1", "e7e8"]
                        while !Task.isCancelled {
                            for uci in moves {
                                try? await Task.sleep(for: .milliseconds(600))
                                guard !Task.isCancelled else { return }
                                let m = Move(uci: uci)!
                                ply += 1
                                let audio = sound.begin(m, before: pos, ply: ply)
                                if let pace = PaceSettings.read().options(for: chapterID).pace {
                                    _ = await scene.present(m, before: pos, ply: 0, pace: pace,
                                                            reduced: UIAccessibility.isReduceMotionEnabled,
                                                            cinematic: cinematic, audio: audio)
                                } else {
                                    await scene.applyLegacy(m, before: pos, fast: false,
                                                            reducedMotion: UIAccessibility.isReduceMotionEnabled, audio: audio)
                                }
                                pos = pos.applying(m)!
                            }
                        }
                    }
                }
                #endif
            } catch {
                guard !Task.isCancelled else { return }
                loadFailed = true
                onFailure()
            }
        } update: { _ in
            guard isReady else { return }
            if let orbit { scene.showFigures(visibleFigures, yaw: orbit.yaw, pair: visiblePair) }
            scene.highlight(selected: vm.selected, targets: vm.targets, preview: vm.opponentPreview,
                            last: vm.isInputLocked ? nil : vm.game.moves.last, position: vm.game.position)
        }
        .realityViewCameraControls(.none)
        .onChange(of: preferredFigures, initial: true) { _, style in figures = style }
        .task(id: waitingForFrame && scenePhase == .active && !tactical) {
            // A device may never deliver a usable GPU readback. Count only
            // foreground time after loading, then use the existing 2D board.
            // The first launch after installing also compiles every shader here.
            guard waitingForFrame, scenePhase == .active, !tactical else { return }
            do { try await Task.sleep(for: .seconds(45)) } catch { return }
            guard waitingForFrame, !isGone, !isReady, !Task.isCancelled else { return }
            waitingForFrame = false
            vm.onMoveApplied = nil
            loadFailed = true
            onFailure()
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            if viewSize != .zero, size != viewSize { cinematic.playback?.finish(.cancel) }
            viewSize = size
            if size.width > 0 { scene.aspect = Float(size.height / size.width) }
        }
        .gesture(
            SpatialTapGesture().onEnded { value in
                handleTap(at: value.location)
            }
        )
        .highPriorityGesture(
            DragGesture(minimumDistance: 12).onChanged { value in
                if cinematic.isControllingCamera { ignoringDrag = true; return }
                guard isReady, !ignoringDrag, !isPinching, let current = orbit, viewSize.width > 0 else { return }
                flight = nil
                let start = gestureStart ?? current
                gestureStart = start
                var next = start
                next.yaw = start.yaw - Float(value.translation.width / viewSize.width) * .pi
                next.pitch = (start.pitch + Float(value.translation.height / viewSize.height) * 1.6)
                    .clamped(to: next.allowedPitchRange)
                applyCamera(next)
            }.onEnded { _ in
                gestureStart = nil
                ignoringDrag = false
            }
        )
        .simultaneousGesture(
            MagnifyGesture().updating($isPinching) { _, active, _ in active = true }.onChanged { value in
                if cinematic.isControllingCamera { ignoringPinch = true; return }
                guard isReady, !ignoringPinch, let current = orbit else { return }
                if pinchStart == nil {
                    flight = nil
                    pinchStart = current
                    pinchTarget = sceneCamera.flatMap {
                        TapRaycast.pointOnBoard(at: value.startLocation, in: viewSize, camera: $0)
                    } ?? current.focus
                    gestureStart = nil
                }
                guard let start = pinchStart, let point = pinchTarget else { return }
                applyCamera(start.zoomed(to: start.distance / Float(value.magnification), toward: point,
                                         defaultFocus: home(for: vm.human).focus))
            }
        )
        .onChange(of: vm.human) { _, side in
            cinematic.reset()
            flight = nil
            gestureStart = nil
            pinchStart = nil
            scene.faceArena(side)
            applyCamera(home(for: side))
        }
        .onChange(of: recenter) { _, _ in
            fly(to: home(for: vm.human))
        }
        .onLongPressGesture(minimumDuration: 0.6, maximumDistance: 8) {
            guard isReady, !tactical, !cinematic.isControllingCamera else { return }
            fly(to: OrbitCamera.panorama(human: vm.human))
        }
        .onChange(of: tactical) { _, enabled in
            // Keep the view and its single onMoveApplied callback alive when changing modes.
            cinematic.reset()
            flight = nil
            scene.setMotionEnabled(allowsMotion && !enabled && !reducedMotion && scenePhase == .active)
            scene.root.isEnabled = !enabled
        }
        .overlay {
            if isReady, !tactical, !cinematic.isControllingCamera, orbit != nil, let camera = sceneCamera {
                ArenaBadges(badges: badges(for: TapRaycast.projection(viewSize, camera)))
            }
        }
        .overlay {
            if loadFailed {
                Text("board.loadError")
                    .multilineTextAlignment(.center)
                    .padding(24)
            } else if !isReady {
                ZStack {
                    Royal.night.ignoresSafeArea()
                    VStack(spacing: 0) {
                        RoyalCover(chapterID: chapter?.id)
                            .aspectRatio(1, contentMode: .fit)
                            .overlay(LinearGradient(colors: [Royal.night, .clear, .clear, Royal.night],
                                                    startPoint: .top, endPoint: .bottom))
                        ProgressView("board.loading").tint(Royal.brass)
                    }
                }
                .allowsHitTesting(false)
            }
        }
        #if DEBUG
        .overlay(alignment: .trailing) {
            if fps.enabled, isReady {
                Text(fps.label)
                    .font(.system(.caption2, design: .monospaced).weight(.semibold))
                    .padding(6)
                    .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 5))
                    .foregroundStyle(.white)
                    .padding(8)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        #endif
        .onChange(of: reducedMotion) { _, value in
            if value, let flight {
                self.flight = nil
                applyCamera(flight.end)
            }
            scene.setMotionEnabled(allowsMotion && !tactical && scenePhase == .active && !value)
            cinematic.setMotionEnabled(scenePhase == .active && !value)
            if value { cinematic.reset() }
        }
        .onChange(of: isPinching) { _, active in
            if !active {
                pinchStart = nil
                pinchTarget = nil
                ignoringPinch = false
            }
        }
        .onChange(of: cinematic.isControllingCamera) { _, _ in
            gestureStart = nil
            pinchStart = nil
            pinchTarget = nil
            ignoringDrag = false
            ignoringPinch = false
        }
        .onChange(of: scenePhase) { _, value in
            scene.suspended = value != .active
            if scene.suspended {
                flight = nil
                cinematic.reset()
            }
            scene.setMotionEnabled(allowsMotion && !tactical && value == .active && !reducedMotion)
            cinematic.setMotionEnabled(value == .active && !reducedMotion)
            #if DEBUG
            fps.reset()
            #endif
        }
        .onDisappear {
            flight = nil
            isGone = true
            scene.suspended = true
            if isReady || waitingForFrame { vm.onMoveApplied = nil }
            sceneUpdates?.cancel()
            sceneUpdates = nil
            scene.setMotionEnabled(false)
            cinematic.detach()
            #if DEBUG
            demoWalk?.cancel()
            demoWalk = nil
            fps.reset()
            #endif
        }
        .accessibilityRepresentation {
            VStack {
                ForEach(ranks, id: \.self) { rank in
                    HStack {
                        ForEach(files, id: \.self) { file in
                            let square = Square(file: file, rank: rank)!
                            Button(square.algebraic) { onTap(square) }
                                .accessibilityLabel(squareLabel(square))
                                .accessibilityHint(vm.targets.contains(square) ? Text("board.legalTarget") : Text("board.selectHint"))
                                .accessibilityValue(Text(verbatim: vm.opponentPreview?.markerName(on: square) ?? ""))
                                .accessibilityAddTraits(vm.selected == square || vm.opponentPreview?.origin == square ? .isSelected : [])
                                .disabled(!isReady || vm.isInputLocked || vm.game.status != .ongoing)
                        }
                    }
                }
            }
            .accessibilityLabel(Text("board.title"))
        }
    }

    private var sceneCamera: PerspectiveCamera? {
        scene.root.children.compactMap { $0 as? PerspectiveCamera }.first
    }

    private func home(for side: Side) -> OrbitCamera {
        OrbitCamera.initial(human: side, look: look, angled: trialLook == nil && angled)
    }

    private var visibleFigures: ArenaFigures {
        guard trialLook == nil, look == .oversized, let orbit else { return .models }
        return figures.visible(pitch: orbit.pitch, closeup: cinematic.isControllingCamera)
    }

    private var visiblePair: ArenaPair? {
        guard visibleFigures == .paired, let orbit else { return nil }
        return ArenaPair(yaw: orbit.yaw, modelScale: modelScale,
                         symbolWidth: symbolWidth, transparency: modelTransparency,
                         symbolTransparency: symbolTransparency)
    }

    private func badges(for lens: BoardProjection) -> [BoardProjection.Badge] {
        guard visibleFigures == .badges else { return [] }
        return lens.badges(in: vm.game.position, movingFrom: movingFrom)
    }

    private func fly(to target: OrbitCamera) {
        guard look.usesBoardLens, !reducedMotion, allowsMotion, let start = orbit,
              !cinematic.isControllingCamera else {
            flight = nil
            applyCamera(target)
            return
        }
        flight = OrbitCamera.Flight(start: start, end: target)
    }

    private func applyCamera(_ next: OrbitCamera) {
        guard !cinematic.isControllingCamera else { return }
        orbit = next
        guard let camera = sceneCamera else { return }
        scene.showFigures(visibleFigures, yaw: next.yaw, pair: visiblePair)
        let frame = next.apply(to: camera, look: look, board: vm.game.position)
        if framing != frame { framing = frame }
        fogCamera.matrix = camera.transformMatrix(relativeTo: nil)
    }

    private func handleTap(at location: CGPoint) {
        onTap(nil)
        if cinematic.interruptVictoryTour() { return }
        guard !cinematic.isControllingCamera else { return }
        guard isReady, flight == nil, !vm.isInputLocked, let camera = sceneCamera else { return }
        if look == .oversized, viewSize.width > 0, viewSize.height > 0 {
            let lens = TapRaycast.projection(viewSize, camera)
            let marks = badges(for: lens)
            let point = SIMD2(Float(location.x), Float(location.y))
            if framing > 0.98 || lens.overhead || visibleFigures.baseOpacity > 0 || marks.contains(where: { $0.contains(point) }) {
                onTap(lens.arenaSquare(at: point, position: vm.game.position, targets: vm.targets,
                                       badges: marks, figures: visibleFigures))
                return
            }
        }
        if framing > 0.98 {
            onTap(TapRaycast.boardSquare(at: location, in: viewSize, camera: camera))
            return
        }
        // Own ray cast from the scene camera (see TapRaycast): works regardless of what
        // RealityKit entity hit-testing picks up in the crowded battlefield.
        // Pieces are the scene root's direct children that accept input; slim their bounds
        // so a neighbour's outstretched weapon doesn't steal the tap.
        var pieces: [Square: BoundingBox] = [:]
        for entity in scene.root.children where entity.components[InputTargetComponent.self] != nil {
            guard let square = SquareMapping.square(at: entity.position(relativeTo: scene.root)) else { continue }
            let bounds = entity.visualBounds(relativeTo: nil)
            let center = SquareMapping.world(square)
            pieces[square] = BoundingBox(min: [max(bounds.min.x, center.x - 0.36), 0, max(bounds.min.z, center.z - 0.36)],
                                         max: [min(bounds.max.x, center.x + 0.36), bounds.max.y,
                                               min(bounds.max.z, center.z + 0.36)])
        }
        // Never turn a near miss into an adjacent move. Only actual bounds can extend past a square.
        onTap(TapRaycast.square(at: location, in: viewSize, camera: camera, pieces: pieces))
    }

    private var ranks: [Int] { vm.human == .white ? Array((0..<8).reversed()) : Array(0..<8) }
    private var files: [Int] { vm.human == .white ? Array(0..<8) : Array((0..<8).reversed()) }

    private func squareLabel(_ square: Square) -> Text {
        guard let piece = vm.game.position[square] else { return Text("board.empty \(square.algebraic)") }
        let name = PieceNames.label(for: piece)
        let side = L.text(piece.side == .white ? "side.white" : "side.black")
        return Text("board.piece \(square.algebraic) \(name) \(side)")
    }
}
