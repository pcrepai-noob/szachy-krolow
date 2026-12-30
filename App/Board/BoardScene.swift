import ChessCore
import GameFlow
import RealityKit
import UIKit

@MainActor
final class BoardScene {
    let root = Entity()
    private(set) var theme: BattlefieldTheme?
    private(set) var cameraTransform = matrix_identity_float4x4
    private var factory: any PieceEntityFactory
    private weak var north: Entity?
    private weak var south: Entity?
    private weak var east: Entity?
    private weak var west: Entity?
    private let animator = PieceAnimator()
    private var history = MotionHistory()
    var aspect: Float = 1.33
    var suspended = false
    private let armies = BattlefieldArmies()
    private let weather = BattlefieldWeather()
    private let fires = BattlefieldFires()
    private var sceneryAnimations: [AnimationPlaybackController] = []
    private var motionEnabled = true
    private var arenaSide: Side?
    private var pieces: [Square: Entity] = [:]
    private var figures = ArenaFigures.models
    private var visiblePair: ArenaPair?
    private var glyphYaw: Float = 0
    private var solidActors: [Entity] = []
    private let highlights = Entity()
    private let marks = FieldMarks()
    private var lightSource: Entity?
    private weak var camera: PerspectiveCamera?
    private var highlighted: (selected: Square?, targets: Set<Square>, preview: OpponentPreview?, last: Move?)?
    private var resultShown = false

    init(factory: any PieceEntityFactory = LivingPieceFactory()) {
        self.factory = factory
    }

    func build(position: Position, human: Side, theme: BattlefieldTheme? = nil,
               chapterID: String = "grunwald-1410", look: GrunwaldLook = .oversized, fixed: Bool = false) async throws -> EnvironmentResource {
        let prefix = chapterID == "grunwald-1410" ? "" : chapterID + "_"
        let style = look
        let arena = style == .oversized
        arenaSide = arena ? human : nil
        let clear = style != .original
        let models = switch style {
        case .oversized: prefix.isEmpty ? "GrunwaldArena" : prefix
        case .legacyD: "GrunwaldD"
        case .silhouette: "GrunwaldC"
        default: prefix
        }
        BattlefieldModels.shared.prepare(prefix: models)
        history = MotionHistory(look: style)
        if !prefix.isEmpty || style == .silhouette || style.usesBoardLens {
            factory = LivingPieceFactory(prefix: prefix, look: style, measurements: theme?.pieceMeasurements ?? [:])
        }
        let environment = try await BattlefieldEnvironment.load(theme: theme, arena: arena && prefix.isEmpty)
        guard let loaded = environment.theme, loaded.id == theme?.id, environment.scenery != nil else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.theme = environment.theme
        if let scenery = environment.scenery {
            north = scenery.findEntity(named: "VistaNorth")
            south = scenery.findEntity(named: "VistaSouth")
            prepareScenery(scenery)
            root.addChild(scenery)
            if arena {
                east = scenery.findEntity(named: "VistaEast")
                west = scenery.findEntity(named: "VistaWest")
                let coals = (0..<4).compactMap { scenery.findEntity(named: "Hearth\($0)")?.position(relativeTo: root) }
                // Keep both lights available to the duel director.
                await fires.build(at: coals, dynamicLights: false)
                root.addChild(fires.root)
            }
        }
        // The new USDZ contains all 64 beveled slabs. TapRaycast resolves the
        // plane analytically, so no duplicate visual or collision geometry is needed.
        if !arena && prefix.isEmpty && self.theme?.id != "grunwald-choragwie" {
            root.addChild(try await BattlefieldGround.make(hasScenery: environment.scenery != nil))
        }
        await marks.prepare(bases: clear && !style.usesBoardLens, jump: arena || prefix.isEmpty, arena: arena && !fixed)
        for rank in 0..<8 {
            for file in 0..<8 {
                let square = Square(file: file, rank: rank)!
                if let piece = position[square] {
                    let entity = await factory.entity(for: piece)
                    entity.position = SquareMapping.world(square)
                    if arena, piece.kind == .knight {
                        entity.orientation = OversizedPiece.knightRest(at: square, side: piece.side)
                    }
                    marks.attachContact(to: entity, role: piece.kind, side: piece.side)
                    pieces[square] = entity
                    root.addChild(entity)
                    animator.startIdle(on: entity, fixed: fixed)
                }
            }
        }
        root.addChild(highlights)
        let camera = BattlefieldEnvironment.camera(human: human)
        self.camera = camera
        cameraTransform = camera.transform.matrix
        root.addChild(camera)
        if !arena {
            await armies.build(human: human, prefix: prefix, groundY: self.theme?.groundY ?? -0.03,
                               clear: clear && !style.usesBoardLens, fixed: fixed)
            root.addChild(armies.root)
            try await weather.build(fog: self.theme?.fog)
            root.addChild(weather.root)
            await fires.build(at: self.theme?.fires ?? [])
            root.addChild(fires.root)
        }
        lightSource = BattlefieldEnvironment.lighting(environment: environment.sky, human: human, theme: self.theme,
                                                      clear: clear, arena: arena, in: root)
        illuminate(root)
        return environment.sky
    }

    func faceArena(_ side: Side) {
        guard arenaSide != nil, arenaSide != side else { return }
        arenaSide = side
        BattlefieldEnvironment.orientArenaLights(human: side, in: root)
    }

    func showFigures(_ style: ArenaFigures, yaw: Float, pair: ArenaPair?) {
        let turnOnly = style == figures && pair?.modelOpacity == visiblePair?.modelOpacity
            && pair?.symbolOpacity == visiblePair?.symbolOpacity
        guard arenaSide != nil, !turnOnly || pair != visiblePair || (style.baseOpacity > 0 && glyphYaw != yaw) else { return }
        figures = style
        visiblePair = pair
        glyphYaw = yaw
        for piece in pieces.values where !solidActors.contains(where: { $0 === piece }) {
            marks.display(style, on: piece, yaw: yaw, pair: pair, turnOnly: turnOnly)
        }
    }

    func setMotionEnabled(_ enabled: Bool) {
        motionEnabled = enabled
        armies.setMotionEnabled(enabled)
        animator.setMotionEnabled(enabled)
        fires.setMotionEnabled(enabled)
        for animation in sceneryAnimations {
            if enabled { animation.resume() }
            else { animation.pause() }
        }
    }

    func update(deltaTime: TimeInterval) {
        if arenaSide != nil {
            if let eye = camera?.position(relativeTo: root) {
                // The gates and towers are higher than the Grunwald tents.
                // Geometry tests check both sightlines from the nearest board edge.
                let end = 4 + eye.y / (theme?.id == "grunwald-choragwie" ? 0.95 : 1.15)
                let flank = 4 + eye.y / 0.60
                if north?.isEnabled != (eye.z >= -end) { north?.isEnabled = eye.z >= -end }
                if south?.isEnabled != (eye.z <= end) { south?.isEnabled = eye.z <= end }
                if east?.isEnabled != (eye.x <= flank) { east?.isEnabled = eye.x <= flank }
                if west?.isEnabled != (eye.x >= -flank) { west?.isEnabled = eye.x >= -flank }
            }
            if motionEnabled { animator.updateDust() }
            return
        }
        // Both approaches are modelled. Cull the near skyline when orbiting below
        // its roofline. This also follows the cinematic camera and local handoff.
        if let eye = camera?.position(relativeTo: root) {
            let high = eye.y > 1.12 * abs(eye.z)
            let showNorth = high || eye.z > -5
            let showSouth = high || eye.z < 5
            if north?.isEnabled != showNorth { north?.isEnabled = showNorth }
            if south?.isEnabled != showSouth { south?.isEnabled = showSouth }
        }
        if motionEnabled {
            armies.update(deltaTime: deltaTime)
            animator.updateDust()
        }
        // CinematicDirector attaches its two duel lights directly to this same root.
        let otherLights = root.children.filter {
            $0.isEnabled && ($0.components[DirectionalLightComponent.self] != nil
                || $0.components[SpotLightComponent.self] != nil || $0.components[PointLightComponent.self] != nil)
        }.count
        fires.update(deltaTime: deltaTime, lightBudget: max(0, 4 - otherLights))
        weather.update(deltaTime: motionEnabled ? deltaTime : 0,
                       cameraPosition: camera?.position(relativeTo: nil) ?? .zero)
    }

    func highlight(selected: Square?, targets: Set<Square>, preview: OpponentPreview?, last: Move?, position: Position) {
        if let highlighted, highlighted.selected == selected, highlighted.targets == targets,
           highlighted.preview == preview, highlighted.last == last { return }
        highlighted = (selected, targets, preview, last)
        highlights.children.removeAll()
        if let selected {
            for target in targets {
                let capture = BoardLayout.isCapture(from: selected, to: target, position: position)
                if !marks.add(capture ? .capture : .step, at: target, to: highlights) {
                    outline(target, color: capture ? .systemRed : .systemGreen, width: 0.045)
                }
            }
            if !marks.add(.selected, at: selected, to: highlights) {
                outline(selected, color: .systemYellow, width: 0.065)
            }
        } else if let preview {
            if !marks.add(.inspected, at: preview.origin, to: highlights) {
                outline(preview.origin, color: .systemCyan, width: 0.065)
            }
            for square in preview.targets {
                let capture = preview.captures.contains(square)
                if !marks.add(capture ? .possibleCapture : .possibleStep, at: square, to: highlights) {
                    outline(square, color: .systemCyan, width: capture ? 0.055 : 0.025)
                }
            }
        } else if let last {
            marks.add(.origin, at: last.from, to: highlights)
            marks.add(.destination, at: last.to, to: highlights)
        }
    }

    /// The chess move has already been committed. Index the final squares once,
    /// even if the user skips, changes view or backgrounds the app mid-frame.
    func present(_ move: Move, before: Position, ply: Int, pace: GamePace, reduced: Bool,
                 cinematic: CinematicDirector, audio: @escaping (MotionEvent) -> Void) async -> MotionPlayback.End {
        guard let entity = pieces[move.from] else { return .cancel }
        #if DEBUG
        let started = ContinuousClock.now
        let forced = UserDefaults.standard.integer(forKey: "grunwald.motionVariant")
        #else
        let forced: Int? = nil
        #endif
        let plan = history.plan(move, before: before, ply: ply, pace: pace, reduced: reduced,
                                asset: entity.name, attackDuration: PieceClips.load(for: entity)?.attack.duration ?? 0,
                                forced: forced, aspect: aspect)
        var promoted: Entity?
        if let promotion = move.promotion {
            let model = await factory.entity(for: Piece(kind: promotion, side: plan.piece.side))
            model.position = plan.destination
            if plan.look == .oversized, promotion == .knight {
                model.orientation = OversizedPiece.knightRest(at: move.to, side: plan.piece.side)
            }
            marks.attachContact(to: model, role: promotion, side: plan.piece.side)
            illuminate(model)
            promoted = model
        }
        // Keep the small actors in their lanes on quiet moves, including castling.
        // Combat needs the original scale and reach for contact.
        let boardPair = visiblePair
        let pair = plan.victimPiece == nil ? boardPair : nil
        let boardStyle = figures
        let (victim, guardPiece) = plan.place(in: &pieces, promoted: promoted)
        solidActors = [entity, victim, guardPiece].compactMap { $0 }
        for piece in solidActors {
            if pair != nil { marks.beginMove(on: piece) }
            else { marks.display(.models, on: piece, yaw: glyphYaw) }
        }
        defer {
            for piece in solidActors where piece.parent === root {
                marks.display(figures, on: piece, yaw: glyphYaw, pair: visiblePair)
            }
            if let promoted { marks.display(figures, on: promoted, yaw: glyphYaw, pair: visiblePair) }
            solidActors.removeAll()
        }
        let sun = arenaSide.map { BattlefieldEnvironment.arenaSun($0) } ?? theme?.sun.from ?? [-14, 7, -28]
        let occluders = plan.shot?.dimmed.compactMap { pieces[$0] } ?? []
        let run = animator.playback(plan, entity: entity, victim: victim, guardPiece: guardPiece,
                                    occluders: occluders, sun: sun, marks: marks, pair: pair,
                                    cinematic: cinematic, cameraCut: { [weak self] active in
            // A long approach can precede the cut. Switch the rest of the army
            // on the actual camera frame so it never grows in the board view.
            guard let self else { return }
            self.showFigures(active ? .models : boardStyle, yaw: self.glyphYaw, pair: active ? nil : boardPair)
        }) { [weak self] event in
            self?.onMotionEvent(event, plan: plan, audio: audio)
        }
        if suspended || Task.isCancelled {
            run.finish(.cancel)
        } else if !root.isEnabled {
            run.completeImmediately()
        } else {
            // Asset loading and camera selection must not consume the first steps.
            await cinematic.play(run, from: .now)
        }
        if let promoted {
            animator.stopLoop(on: entity)
            entity.removeFromParent()
            root.addChild(promoted)
            animator.startIdle(on: promoted)
        }
        #if DEBUG
        if victim != nil {
            print("START capture \(move.uci) elapsed=\(started.duration(to: .now)) pace=\(pace) variant=\(plan.variant) id=\(run.id)")
        }
        #endif
        return run.end ?? .cancel
    }

    private func onMotionEvent(_ event: MotionEvent, plan: GrunwaldMotion, audio: (MotionEvent) -> Void) {
        audio(event)
        guard event == .contact else { return }
        armies.cheer(side: plan.piece.side)
        if !plan.reduced { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    }

    func applyLegacy(_ move: Move, before: Position, fast: Bool, reducedMotion: Bool,
                     cinematic: CinematicDirector? = nil, audio: (MotionEvent) -> Void) async {
        guard let piece = before[move.from], let entity = pieces.removeValue(forKey: move.from) else { return }
        let capture = CapturePlan.make(move: move, before: before, fast: fast, reducedMotion: reducedMotion)
        let victim = capture.flatMap { pieces.removeValue(forKey: $0.capturedSquare) }
        let plan = BattlefieldMovePlan.make(move: move, piece: piece, fast: fast, reducedMotion: reducedMotion)
        pieces[move.to] = entity

        var castlingRook: (entity: Entity, from: Square, to: Square)?
        if piece.kind == .king, abs(move.to.file - move.from.file) == 2 {
            let kingSide = move.to.file > move.from.file
            let from = Square(file: kingSide ? 7 : 0, rank: move.from.rank)!
            let to = Square(file: kingSide ? 5 : 3, rank: move.from.rank)!
            if let rook = pieces.removeValue(forKey: from) {
                pieces[to] = rook
                castlingRook = (rook, from, to)
            }
        }
        if let capture, let victim, !reducedMotion {
            #if DEBUG
            let started = ContinuousClock.now
            defer { print("START capture \(move.uci) elapsed=\(started.duration(to: .now)) fast=\(fast)") }
            #endif
            if !fast, let capturedPiece = before[capture.capturedSquare] {
                await cinematic?.beginCapture(attacker: entity.position, victim: victim.position, duration: capture.duration,
                                              caption: .init(attacker: piece, victim: capturedPiece), others: Array(pieces.values))
            }
            audio(.step)
            await animator.captureLegacy(capture, entity: entity, victim: victim, to: move.to,
                                         jumping: piece.kind == .knight, onImpact: {
                armies.cheer(side: piece.side)
                audio(.contact)
            }, onFall: { audio(.fade) })
            await cinematic?.endCapture()
        } else if let castlingRook {
            audio(.step)
            let rookMove = Move(from: castlingRook.from, to: castlingRook.to)
            let rookPlan = reducedMotion ? MovePlan(duration: 0, style: .slide)
                : MovePlan.make(move: rookMove, piece: Piece(kind: .rook, side: piece.side), fast: fast)
            async let kingAnimation: Void = animator.perform(plan, entity: entity, from: move.from, to: move.to)
            await animator.perform(rookPlan, entity: castlingRook.entity, from: rookMove.from, to: rookMove.to, castlingGuard: true)
            await kingAnimation
        } else {
            audio(.step)
            if let victim {
                animator.stopLoop(on: victim)
                victim.removeFromParent()
                audio(.contact)
                audio(.fade)
            }
            await animator.perform(plan, entity: entity, from: move.from, to: move.to)
        }
        if let promotion = move.promotion {
            animator.stopLoop(on: entity)
            entity.removeFromParent()
            let promoted = await factory.entity(for: Piece(kind: promotion, side: piece.side))
            promoted.position = SquareMapping.world(move.to)
            marks.attachContact(to: promoted, role: promotion, side: piece.side)
            illuminate(promoted)
            pieces[move.to] = promoted
            root.addChild(promoted)
            animator.startIdle(on: promoted)
        }
    }

    func react(to game: Game, cinematic: CinematicDirector, reducedMotion: Bool, grunwald: Bool = false) async {
        guard !resultShown, !Task.isCancelled else { return }
        switch game.status {
        case .ongoing:
            guard game.position.isInCheck else { return }
            let checked = game.position.sideToMove
            armies.cheer(side: checked == .white ? .black : .white)
            armies.sway(side: checked)
            if let king = pieces.first(where: { game.position[$0.key] == Piece(kind: .king, side: checked) })?.value,
               let attacker = CheckReaction.attacker(in: game.position, preferring: game.moves.last?.to) {
                await animator.face(king, toward: SquareMapping.world(attacker), reducedMotion: reducedMotion || grunwald)
            }
        case .checkmate(let winner):
            resultShown = true
            armies.cheer(side: winner, indefinitely: true)
            if let king = pieces.first(where: { game.position[$0.key] == Piece(kind: .king, side: winner) })?.value {
                animator.startCheer(on: king)
            }
            let defeated: Side = winner == .white ? .black : .white
            if let king = pieces.first(where: { game.position[$0.key] == Piece(kind: .king, side: defeated) })?.value {
                await animator.kneelKing(king, reducedMotion: reducedMotion, waitForEnd: !grunwald)
            }
            if !reducedMotion, !Task.isCancelled { cinematic.startVictoryTour() }
        case .draw:
            resultShown = true
            armies.standDown()
            cinematic.reset()
        }
    }

    private func outline(_ square: Square, color: UIColor, width: Float) {
        let material = UnlitMaterial(color: color)
        for x: Float in [-0.44, 0.44] {
            let line = ModelEntity(mesh: .generateBox(size: [width, 0.012, 0.88]), materials: [material])
            line.position = SquareMapping.world(square) + [x, 0.012, 0]
            highlights.addChild(line)
        }
        for z: Float in [-0.44, 0.44] {
            let line = ModelEntity(mesh: .generateBox(size: [0.88, 0.012, width]), materials: [material])
            line.position = SquareMapping.world(square) + [0, 0.012, z]
            highlights.addChild(line)
        }
    }

    private func illuminate(_ entity: Entity) {
        if let lightSource, entity.components[ModelComponent.self] != nil {
            entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: lightSource))
        }
        for child in entity.children { illuminate(child) }
    }

    private func prepareScenery(_ entity: Entity) {
        entity.components.remove(InputTargetComponent.self)
        entity.components.remove(CollisionComponent.self)
        if entity.components[ModelComponent.self] != nil {
            // The arena slabs receive figure shadows without self-shadow bands.
            entity.components.set(DynamicLightShadowComponent(castsShadow: arenaSide == nil))
        }
        for animation in entity.availableAnimations {
            sceneryAnimations.append(entity.playAnimation(animation.repeat(), startsPaused: !motionEnabled))
        }
        for child in entity.children { prepareScenery(child) }
    }
}
