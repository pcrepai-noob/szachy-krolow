import ChessCore
import GameFlow
import RealityKit
import class SwiftUI.ImageRenderer
import protocol SwiftUI.View
import UIKit

/// One cached, transparent quad per mark. The contact patch is a soft approximation
/// attached to the walking model, independent of the Metal depth buffer.
@MainActor
final class FieldMarks {
    enum Kind: CaseIterable { case lightBase, darkBase, contact, jumpLow, jumpHigh, origin, destination, selected, step, capture, inspected, possibleStep, possibleCapture }
    private var prototypes: [Kind: ModelEntity] = [:]
    private var glyphs: [Piece: ModelEntity] = [:]

    func prepare(bases: Bool, jump: Bool, arena: Bool) async {
        let mesh = MeshResource.generatePlane(width: 1, depth: 1)
        for kind in Kind.allCases {
            if !bases && (kind == .lightBase || kind == .darkBase) { continue }
            if !jump && (kind == .jumpLow || kind == .jumpHigh) { continue }
            guard let cg = Self.draw(kind).cgImage,
                  let tex = try? await TextureResource(image: cg, options: .init(semantic: .color)) else {
                continue
            }
            var material = UnlitMaterial()
            material.color = .init(tint: .white, texture: .init(tex))
            material.blending = .transparent(opacity: .init(floatLiteral: 1))
            material.faceCulling = .none
            let model = ModelEntity(mesh: mesh, materials: [material])
            model.components.set(DynamicLightShadowComponent(castsShadow: false))
            prototypes[kind] = model
        }
        guard arena else { return }
        // Use the very same vector artwork as the flat board. One texture per
        // side and role, including promotion choices missing from a saved game.
        let tile = MeshResource.generatePlane(width: 1, height: 1)
        for side in [Side.white, .black] {
            for kind in PieceKind.allCases {
                let piece = Piece(kind: kind, side: side)
                let renderer = ImageRenderer(content: TacticalGlyph(piece: piece).frame(width: 192, height: 192))
                guard let image = renderer.cgImage,
                      let texture = try? await TextureResource(image: image, options: .init(semantic: .color)) else {
                    continue
                }
                var ink = UnlitMaterial()
                ink.color = .init(tint: .white, texture: .init(texture))
                ink.blending = .transparent(opacity: .init(floatLiteral: 1))
                // The stone carries the symbol. It must never draw through the model.
                ink.readsDepth = true
                ink.writesDepth = false
                let glyph = ModelEntity(mesh: tile, materials: [ink])
                glyph.name = "tactical-base"
                glyph.components.set(DynamicLightShadowComponent(castsShadow: false))
                glyph.position.y = 0.010 // Between the contact shadow and the active-square ring.
                glyph.isEnabled = false
                glyphs[piece] = glyph
            }
        }
    }

    func jumpShadows() -> [ModelEntity] {
        [Kind.jumpLow, .jumpHigh].compactMap { prototypes[$0]?.clone(recursive: false) }
    }

    func attachContact(to piece: Entity, role: PieceKind, side: Side) {
        if let glyph = glyphs[Piece(kind: role, side: side)] {
            piece.addChild(glyph.clone(recursive: false))
        }
        if let base = prototypes[side == .white ? .lightBase : .darkBase]?.clone(recursive: false) {
            base.position.y = 0.011
            piece.addChild(base)
        }
        guard let patch = prototypes[.contact]?.clone(recursive: false) else { return }
        patch.name = "foot-contact"
        patch.position.y = 0.006
        let width: Float = role == .pawn ? 0.71 : (role == .rook ? 0.98 : 0.86)
        patch.scale = [width, 1, role == .knight ? 1 : width * 0.86]
        // Append after the normalization node, the animator uses children.first.
        piece.addChild(patch)
    }

    func beginMove(on piece: Entity) {
        piece.children.first(where: { $0.name == "tactical-base" })?.isEnabled = false
        // Even at 100% transparency the player must see the move.
        setOpacity(1, on: piece)
    }

    private func setOpacity(_ value: Float, on piece: Entity) {
        // Leave the sign and the director's capture fade on separate nodes.
        let shadow = piece.children.first { $0.name == "foot-contact" }
        for case let part? in [piece.children.first, shadow] {
            if value < 1 { part.components.set(OpacityComponent(opacity: value)) }
            else { part.components.remove(OpacityComponent.self) }
        }
    }

    func display(_ style: ArenaFigures, on piece: Entity, yaw: Float, pair: ArenaPair? = nil, turnOnly: Bool = false) {
        guard let glyph = piece.children.first(where: { $0.name == "tactical-base" }),
              let square = SquareMapping.square(at: piece.position) else { return }
        // Always start at the centre, including after switching sides. Never
        // accumulate offsets on the animated body or its normalization node.
        let shift = pair?.modelOffset ?? .zero
        let scale = pair?.modelScale ?? 1
        piece.position = SquareMapping.world(square) + shift
        piece.scale = SIMD3(repeating: scale)
        if !turnOnly {
            let opacity = pair?.symbolOpacity ?? style.baseOpacity
            glyph.isEnabled = opacity > 0
            if opacity > 0 && opacity < 1 { glyph.components.set(OpacityComponent(opacity: opacity)) }
            else { glyph.components.remove(OpacityComponent.self) }
            setOpacity(pair?.modelOpacity ?? style.modelOpacity, on: piece)
        }
        if glyph.isEnabled {
            // Cancel the parent's scale, facing and offset on the stone only.
            let offset = (pair?.symbolOffset ?? .zero) - shift + SIMD3<Float>(0, 0.010, 0)
            glyph.position = piece.orientation.inverse.act(offset) / scale
            glyph.scale = SIMD3(repeating: (pair?.symbolWidth ?? 0.91) / scale)
            glyph.orientation = piece.orientation.inverse * BoardProjection.rotation(yaw: yaw, pitch: .pi / 2)
        }
    }

    @discardableResult
    func add(_ kind: Kind, at square: Square, to parent: Entity) -> Bool {
        guard let mark = prototypes[kind]?.clone(recursive: false) else { return false }
        mark.position = SquareMapping.world(square) + [0, 0.014, 0]
        parent.addChild(mark)
        return true
    }

    private static func draw(_ kind: Kind) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 192, height: 192)
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let ctx = renderer.cgContext
            let center = CGPoint(x: 96, y: 96)
            let gold = UIColor(red: 1, green: 0.81, blue: 0.37, alpha: 1)
            let ink = UIColor(red: 0.06, green: 0.08, blue: 0.09, alpha: 0.88)
            let crimson = UIColor(red: 0.98, green: 0.28, blue: 0.15, alpha: 1)
            func ring(_ radius: CGFloat, _ width: CGFloat, _ color: UIColor) {
                ctx.setStrokeColor(color.cgColor)
                ctx.setLineWidth(width)
                ctx.strokeEllipse(in: CGRect(x: 96-radius, y: 96-radius, width: radius*2, height: radius*2))
            }
            switch kind {
            case .lightBase:
                ring(63, 20, ink)
                ring(63, 12, UIColor(red: 1, green: 0.94, blue: 0.82, alpha: 1))
            case .darkBase:
                let rect = CGRect(x: 40, y: 40, width: 112, height: 112)
                ctx.setStrokeColor(gold.cgColor)
                ctx.stroke(rect, width: 19)
                ctx.setStrokeColor(ink.cgColor)
                ctx.stroke(rect, width: 11)
            case .contact:
                let colors = [0.61, 0.39, 0.13, 0.0].map { UIColor(white: 0, alpha: CGFloat($0)).cgColor } as CFArray
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                             locations: [0, 0.29, 0.62, 1]) {
                    ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                           endCenter: center, endRadius: 95, options: [])
                }
            case .jumpLow, .jumpHigh:
                let edge: CGFloat = kind == .jumpLow ? 0.08 / 0.35 : 0.22 / 0.475
                let colors = [UIColor.black.cgColor, UIColor.clear.cgColor] as CFArray
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                             locations: [1 - edge, 1]) {
                    ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                           endCenter: center, endRadius: 95, options: [.drawsBeforeStartLocation])
                }
            case .inspected, .possibleStep, .possibleCapture:
                let blue = UIColor(red: 0.39, green: 0.91, blue: 1, alpha: 1)
                if kind == .inspected {
                    let rect = CGRect(x: 10, y: 10, width: 172, height: 172)
                    ctx.setFillColor(blue.withAlphaComponent(0.21).cgColor)
                    ctx.fill(rect)
                    ctx.setStrokeColor(ink.cgColor)
                    ctx.stroke(rect, width: 18)
                    ctx.setStrokeColor(blue.cgColor)
                    ctx.stroke(rect, width: 10)
                } else {
                    let radius: CGFloat = kind == .possibleCapture ? 80 : 36
                    let length = 2 * CGFloat.pi * radius / (kind == .possibleCapture ? 12 : 6)
                    ring(radius, 19, ink)
                    ctx.setLineDash(phase: 0, lengths: [length * 0.66, length * 0.34])
                    ring(radius, 10, blue)
                }
            case .step:
                ctx.setFillColor(ink.cgColor)
                ctx.fillEllipse(in: CGRect(x: 68, y: 68, width: 56, height: 56))
                ring(23, 6, gold)
                ctx.setFillColor(gold.cgColor)
                ctx.fillEllipse(in: CGRect(x: 89, y: 89, width: 14, height: 14))
            case .origin, .destination, .selected, .capture:
                let color = kind == .capture ? crimson : gold
                let strong = kind == .capture || kind == .selected
                ctx.setFillColor(color.withAlphaComponent(kind == .origin ? 0.11 : strong ? 0.27 : 0.19).cgColor)
                ctx.fill(CGRect(x: 4, y: 4, width: 184, height: 184))
                if kind == .capture { ring(80, 14, ink); ring(80, 8, crimson) }
                ctx.translateBy(x: 96, y: 96)
                for _ in 0..<4 {
                    let span: CGFloat = strong ? 41 : 60
                    for pass in 0..<2 {
                        ctx.setStrokeColor((pass == 0 ? ink : color).cgColor)
                        ctx.setLineWidth((strong ? 10 : 6) + (pass == 0 ? 6 : 0))
                        ctx.move(to: CGPoint(x: -span, y: -84))
                        ctx.addLine(to: CGPoint(x: -84, y: -84))
                        ctx.addLine(to: CGPoint(x: -84, y: -span))
                        ctx.strokePath()
                    }
                    ctx.rotate(by: .pi / 2)
                }
            }
        }
    }
}

/// Ground marks and contact effects live outside the animated hierarchy.
@MainActor
final class MotionEffects {
    private let plan: GrunwaldMotion
    private let root = Entity()
    private let shadowDirection: SIMD3<Float>
    private let dustOffset: SIMD3<Float>
    private var shadows: [ModelEntity] = []
    private var dust: [ModelEntity] = []
    private var sparks: [ModelEntity] = []
    private var flash: PointLight?
    private weak var patch: Entity?
    private weak var victim: Entity?
    private var tailStart: ContinuousClock.Instant?
    private var bands: [EmberBands] = []
    private static let grain = MeshResource.generateSphere(radius: 1)

    init(plan: GrunwaldMotion, entity: Entity, victim: Entity?, sun: SIMD3<Float>, marks: FieldMarks) {
        self.plan = plan
        self.victim = victim
        dustOffset = entity.position - plan.origin
        let cast = SIMD3<Float>(-sun.x, 0, -sun.z)
        shadowDirection = cast / max(0.001, simd_length(cast))
        entity.parent?.addChild(root)
        if let plume = plan.dust {
            shadows = marks.jumpShadows()
            for shadow in shadows {
                shadow.isEnabled = false
                root.addChild(shadow)
            }
            if let contact = entity.findEntity(named: "foot-contact"), contact.isEnabled { patch = contact }
            dust = particles(plume.count, color: UIColor(red: 0.62, green: 0.43, blue: 0.25, alpha: 1))
        }
        if plan.flash, plan.look == .oversized {
            sparks = particles(ProcessInfo.processInfo.isLowPowerModeEnabled ? 6 : 12,
                               color: UIColor(red: 1, green: 0.94, blue: 0.79, alpha: 1))
        } else if plan.flash {
            let light = PointLight()
            light.light.color = UIColor(red: 1, green: 0.79, blue: 0.38, alpha: 1)
            light.light.attenuationRadius = 2.4
            light.position = plan.contactPoint
            light.isEnabled = false
            root.addChild(light)
            flash = light
            sparks = particles(ProcessInfo.processInfo.isLowPowerModeEnabled ? 8 : 18, color: .systemYellow)
            if let body = victim?.children.first { collectBands(body) }
        }
    }

    private func collectBands(_ node: Entity) {
        if let group = EmberBands(node) { bands.append(group) }
        for child in node.children { collectBands(child) }
    }

    private func particles(_ count: Int, color: UIColor) -> [ModelEntity] {
        let prototype = ModelEntity(mesh: Self.grain, materials: [UnlitMaterial(color: color)])
        prototype.components.set(DynamicLightShadowComponent(castsShadow: false))
        prototype.isEnabled = false
        return (0..<count).map { _ in
            let dot = prototype.clone(recursive: false)
            root.addChild(dot)
            return dot
        }
    }

    func show(_ frame: GrunwaldMotion.Frame) {
        if let shadow = frame.shadow {
            patch?.isEnabled = false
            let blend = (shadow.softness - 0.08) / 0.14
            for (i, mark) in shadows.enumerated() {
                mark.isEnabled = true
                mark.position = frame.foot + shadowDirection * shadow.offset
                mark.position.y = 0.007
                mark.scale = [shadow.diameter, 1, shadow.diameter]
                mark.components.set(OpacityComponent(opacity: shadow.opacity * (i == 0 ? 1 - blend : blend)))
            }
        }
        if let t = frame.takeoffDust { plume(at: plan.origin + dustOffset, progress: t, takeoff: true) }
        else if let t = frame.landingDust { plume(at: plan.stance + dustOffset, progress: t) }
        else { for dot in dust where dot.isEnabled { dot.isEnabled = false } }

        flash?.isEnabled = frame.flash > 0
        flash?.light.intensity = 900 * frame.flash
        for (i, dot) in sparks.enumerated() {
            let t = frame.sparks
            dot.isEnabled = t > 0 && t < 1
            guard dot.isEnabled else { continue }
            let angle = Float(i) * 2.4
            if plan.look == .oversized {
                let velocity = SIMD3<Float>(cos(angle), 0.45 + Float(i % 5) * 0.28, sin(angle)) * 0.27
                let travel = velocity - [0, 0.42 * t, 0]
                dot.position = plan.contactPoint + travel * t
                dot.scale = SIMD3<Float>(0.005, 0.026, 0.005) * (1 - t)
                dot.orientation = simd_quatf(from: [0, 1, 0], to: simd_normalize(velocity - [0, 0.84 * t, 0]))
                continue
            }
            let rise = 0.42 + Float(i % 5) * 0.24
            dot.position = plan.contactPoint + SIMD3(cos(angle) * t, rise * t * (2 - t), sin(angle) * t)
            dot.scale = SIMD3<Float>(0.016, 0.045, 0.016) * (1 - t)
            dot.orientation = simd_quatf(angle: angle, axis: [0, 0, 1])
        }
        if frame.heat > 0 {
            for group in bands { group.show(heat: frame.heat, fade: frame.fade) }
        }
        if frame.fade > 0 {
            victim?.components.set(OpacityComponent(opacity: 1 - frame.fade * frame.fade))
        }
    }

    private func plume(at point: SIMD3<Float>, progress t: Float, takeoff: Bool = false) {
        guard let config = plan.dust else { return }
        for (i, dot) in dust.enumerated() {
            dot.isEnabled = !takeoff || i < dust.count / 2
            let angle = Float(i) * 2.4
            let r = config.radius * (0.25 + 0.75 * t) * (1 - Float(i % 4) * 0.10)
            let y = config.height * 4 * t * (1 - t) * (1 - Float(i % 5) * 0.10)
            dot.position = point + SIMD3(r * cos(angle), 0.045 + y, r * sin(angle))
            dot.scale = SIMD3(repeating: 0.018 + 0.012 * t)
            dot.components.set(OpacityComponent(opacity: config.opacity * (1 - t)))
        }
    }

    func finishWithDust() -> Bool {
        guard plan.landingDust(at: plan.unlock) != nil else { return false }
        patch?.isEnabled = true
        for shadow in shadows { shadow.removeFromParent() }
        tailStart = .now
        return true
    }

    func updateDust() -> Bool {
        guard let tailStart else { return false }
        let elapsed = tailStart.duration(to: .now).components
        let time = plan.unlock + Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
        guard let t = plan.landingDust(at: time) else { remove(); return false }
        plume(at: plan.stance + dustOffset, progress: t)
        return true
    }

    func remove() {
        patch?.isEnabled = true
        root.removeFromParent()
    }
}

/// Partition only the captured instance, preserving vertex buffers, skeletons
/// and UVs. Heat travels from the middle out, then the outer triangles go first.
@MainActor
private final class EmberBands {
    private let node: Entity
    private var model: ModelComponent
    private let originals: [any Material]
    private let levels: [Int]
    private var last = -1
    private static let count = 7

    init?(_ node: Entity) {
        guard var model = node.components[ModelComponent.self] else { return nil }
        var contents = model.mesh.contents
        var levels: [Int] = [], materials: [any Material] = []
        for source in contents.models {
            var parts = [MeshResource.Part]()
            for part in source.parts {
                guard let indices = part.triangleIndices?.elements, !indices.isEmpty,
                      model.materials.indices.contains(part.materialIndex) else { return nil }
                let points = part.positions.elements
                guard let first = points.first, indices.allSatisfy({ $0 < points.count }) else { return nil }
                var low = first, high = first
                for p in points { low = simd_min(low, p); high = simd_max(high, p) }
                let center = (low + high) / 2
                let extent = simd_max((high - low) / 2, SIMD3(repeating: 0.0001))
                var groups = Array(repeating: [UInt32](), count: Self.count)
                for i in stride(from: 0, to: indices.count - 2, by: 3) {
                    let p = points[Int(indices[i])]
                    let distance = simd_length((p - center) / extent)
                    let noise = Float(i % 17) / 100
                    let level = min(Self.count - 1, Int(max(0, distance - 0.35 + noise) * 7))
                    groups[level].append(contentsOf: indices[i...i + 2])
                }
                for (level, triangles) in groups.enumerated() where !triangles.isEmpty {
                    var split = part
                    split.id = "\(part.id)-\(level)"
                    split.triangleIndices = .init(triangles)
                    split.materialIndex = materials.count
                    parts.append(split)
                    materials.append(model.materials[part.materialIndex])
                    levels.append(level)
                }
            }
            contents.models.update(.init(id: source.id, parts: parts))
        }
        guard !levels.isEmpty, let mesh = try? MeshResource.generate(from: contents) else { return nil }
        model.mesh = mesh
        model.materials = materials
        self.node = node
        self.model = model
        self.originals = materials
        self.levels = levels
    }

    func show(heat: Float, fade: Float) {
        let hot = Int(heat * Float(Self.count)), gone = Int(fade * Float(Self.count))
        let key = hot * 10 + gone
        guard key != last else { return }
        last = key
        model.materials = levels.enumerated().map { index, level -> any Material in
            if level > hot { return originals[index] }
            var coal = UnlitMaterial(color: level == min(hot, Self.count - 1 - gone)
                                     ? .systemYellow : UIColor(red: 0.96, green: 0.16, blue: 0.02, alpha: 1))
            coal.faceCulling = .none
            if level >= Self.count - gone {
                coal.blending = .transparent(opacity: .init(floatLiteral: 0))
                coal.writesDepth = false
            }
            return coal
        }
        node.components.set(model)
    }
}
