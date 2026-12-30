import ChessCore
import simd
import XCTest
@testable import GameFlow

final class ArenaTests: XCTestCase {
    func testAllChaptersUseArenaEvenWithOlderSavedLook() {
        for chapter in ["cedynia-972", "niemcza-1017", "krakow-1345", "grunwald-1410", "orsza-1514", "wieden-1683"] {
            for saved in ["A", "B", "C", "D", "Arena", ""] {
                XCTAssertEqual(GrunwaldLook.forChapter(chapter, selection: saved), .oversized, chapter)
            }
        }
        XCTAssertEqual(GrunwaldLook.forChapter(nil), .original)
    }

    func testNaturalHeights() {
        let heights: [(PieceKind, Float)] = [
            (.pawn, 0.94 * 1.55), (.rook, 1.42 * 1.22), (.knight, 1.48 * 1.38),
            (.bishop, 1.28 * 1.55), (.queen, 1.32 * 1.55), (.king, 1.48 * 1.50)
        ]
        for (role, height) in heights {
            for side in [Side.white, .black] {
                let model = OversizedPiece(role, side: side)
                XCTAssertEqual(model.scale.x, model.scale.y)
                XCTAssertEqual(model.scale.y, model.scale.z)
                XCTAssertEqual(OversizedPiece.size(role, side: side).y, height, accuracy: 0.00001)
            }
        }
    }

    func testIdleDimensionsIncludingWeaponAndCrown() {
        // Measured independently from the skinned USD points at t=0.
        let spans: [(PieceKind, SIMD2<Float>, SIMD2<Float>)] = [
            (.pawn, [0.83020, 0.98487], [0.62798, 0.97025]),
            (.rook, [1.15766, 0.80489], [1.12831, 0.87219]),
            (.knight, [0.83662, 1.79919], [0.70515, 1.49792]),
            (.bishop, [0.87726, 0.87110], [0.82828, 1.07156]),
            (.queen, [1.14420, 1.07096], [1.14420, 1.07096]),
            (.king, [0.92423, 1.09694], [1.05934, 0.97007])
        ]
        for (role, white, black) in spans {
            for side in [Side.white, .black] {
                let v = OversizedPiece.size(role, side: side)
                XCTAssertLessThan(simd_distance([v.x, v.z], side == .white ? white : black), 0.00002)
            }
        }
    }

    func testArenaSolesRestOnBoardWithoutPlinth() {
        // Lowest sole vertices of the first skinned idle frame in USD world space.
        let soles: [(PieceKind, Float, Float)] = [
            (.pawn, 0.4847020, 0.4786689), (.rook, 0.5007576, 0.5074949),
            (.knight, 0.6500000, 0.6499998), (.bishop, 0.4775176, 0.4713808),
            (.queen, -0.0008183, -0.0008183), (.king, 0.4735099, 0.4686767)
        ]
        for (role, white, black) in soles {
            for side in [Side.white, .black] {
                let model = OversizedPiece(role, side: side)
                let sole = side == .white ? white : black
                XCTAssertEqual(model.translation.y + sole * model.scale.y, 0, accuracy: 0.00001)
            }
        }
    }

    func testBlankOrBlackFramesCannotRevealArena() {
        var gate = ArenaReadiness()
        let wood = [UInt8](repeating: 130, count: 32)
        let black = [UInt8](repeating: 0, count: 32)
        let lit = [UInt8](repeating: 64, count: 32)
        for _ in 0..<12 {
            gate.rendered(board: black, figures: lit)
            gate.rendered(board: wood, figures: black)
            XCTAssertFalse(gate.ready)
        }
        for _ in 0..<3 { gate.rendered(board: wood, figures: lit) }
        XCTAssertFalse(gate.ready)
        gate.rendered(board: wood, figures: black)
        for _ in 0..<3 { gate.rendered(board: wood, figures: lit) }
        XCTAssertFalse(gate.ready)
        gate.rendered(board: wood, figures: lit)
        XCTAssertTrue(gate.ready)
    }

    func testArenaGridAndTapsFromBothSides() throws {
        let look = GrunwaldLook.forChapter("grunwald-1410", selection: nil)
        for yaw: Float in [0, .pi] {
            let rotation = simd_quatf(angle: yaw, axis: [0, 1, 0]) * simd_quatf(angle: -look.pitch, axis: [1, 0, 0])
            for position in TrialPositions.fixed {
                let lens = look.lens(orbit: look.orbitDistance, pitch: look.pitch, yaw: yaw, position: position)
                XCTAssertGreaterThan(lens.board, 0.98)
                let eye = rotation.act([0, 0, lens.distance]) + look.initialFocus(yaw: yaw) + [lens.offsetX, 0, 0]
                for w: Float in [320, 375, 402, 430, 440] {
                    let h = w * 1.04
                    let camera = BoardProjection(origin: eye, rotation: rotation, width: w, height: h, horizontalFOV: lens.fov)
                    let z: Float = yaw == 0 ? 4 : -4
                    let a = try XCTUnwrap(camera.project([-4, 0, z]))
                    let b = try XCTUnwrap(camera.project([4, 0, z]))
                    XCTAssertGreaterThanOrEqual(abs(b.x - a.x) / w, 0.94)
                    for i in 0..<64 {
                        let square = Square(file: i % 8, rank: i / 8)!
                        for x: Float in [-0.499, 0, 0.499] {
                            for z: Float in [-0.499, 0, 0.499] {
                                let point = try XCTUnwrap(camera.project(GrunwaldMotion.world(square) + [x, 0, z]))
                                XCTAssertTrue((0...w).contains(point.x) && (0...h).contains(point.y))
                                XCTAssertEqual(camera.square(onBoard: point), square)
                            }
                        }
                    }
                }
            }
        }
    }
}

extension ArenaTests {
    func testPlayingCameraHoldsItsFrameWhenPiecesLeaveTheEdges() {
        let look = GrunwaldLook.oversized
        for yaw: Float in [0, .pi] {
            let empty = Position(fen: "4k3/8/8/8/8/8/8/4K3 w - - 0 1")!
            let initial = look.lens(orbit: 23, pitch: look.pitch, yaw: yaw, position: .start)
            let final = look.lens(orbit: 23, pitch: look.pitch, yaw: yaw, position: empty)
            XCTAssertEqual(initial.distance, final.distance)
            XCTAssertEqual(initial.fov, final.fov)
            XCTAssertEqual(initial.offsetX, final.offsetX)
        }
    }

    func testOversizedCrownAndLegalTileAreTappableFromBothSides() throws {
        let look = GrunwaldLook.oversized
        for yaw: Float in [0, .pi] {
            let rot = simd_quatf(angle: yaw, axis: [0,1,0]) * simd_quatf(angle: -look.pitch, axis: [1,0,0])
            let lens = look.lens(orbit: 23, pitch: look.pitch, yaw: yaw, position: .start)
            let eye = rot.act([0,0,lens.distance]) + look.initialFocus(yaw: yaw) + [lens.offsetX,0,0]
            let camera = BoardProjection(origin: eye, rotation: rot, width: 402, height: 874, horizontalFOV: lens.fov)
            for file in 0..<8 {
                let piece = Square(file: file, rank: yaw == 0 ? 0 : 7)!
                let pawn = Square(file: file, rank: yaw == 0 ? 1 : 6)!
                let height = look.size(of: Position.start[piece]!).y
                let crown = try XCTUnwrap(camera.project(GrunwaldMotion.world(piece) + [0,height * 0.85,0]))
                XCTAssertEqual(camera.arenaSquare(at: crown, position: .start, targets: []), piece)
                let pawnCenter = try XCTUnwrap(camera.project(GrunwaldMotion.world(pawn) + [0,0.93,0]))
                XCTAssertEqual(camera.arenaSquare(at: pawnCenter, position: .start, targets: []), pawn)
                XCTAssertEqual(camera.arenaSquare(at: crown, position: .start, targets: [pawn]), pawn)
            }
        }
    }
}

extension ArenaTests {
    func testKnightFacesIntoBoardAndTapsOnItsMuzzleFindTheRider() throws {
        let look = GrunwaldLook.oversized
        for yaw: Float in [0, .pi] {
            let rot = simd_quatf(angle: yaw, axis: [0, 1, 0]) * simd_quatf(angle: -look.pitch, axis: [1, 0, 0])
            let lens = look.lens(orbit: 23, pitch: look.pitch, yaw: yaw)
            let eye = rot.act([0, 0, lens.distance]) + look.initialFocus(yaw: yaw) + [lens.offsetX, 0, 0]
            let camera = BoardProjection(origin: eye,
                                         rotation: rot, width: 375, height: 812, horizontalFOV: lens.fov)
            for name in ["b1", "g1", "b8", "g8"] {
                let square = Square(name)!
                let side = Position.start[square]!.side
                let turn = OversizedPiece.knightRest(at: square, side: side)
                let nose: SIMD3<Float> = side == .white ? [0.103, 1.21, 0.861] : [0.088, 1.194, 0.736]
                let center = GrunwaldMotion.world(square)
                let head = center + turn.act(nose)
                XCTAssertLessThan(abs(head.x), abs(center.x) - 0.3)
                let tap = try XCTUnwrap(camera.project(head))
                XCTAssertEqual(camera.arenaSquare(at: tap, position: .start, targets: []), square, name)
                let rider: SIMD3<Float> = side == .white ? [-0.077, 1.873, 0.181] : [-0.13, 1.895, 0.297]
                let helmet = try XCTUnwrap(camera.project(center + turn.act(rider)))
                XCTAssertEqual(camera.arenaSquare(at: helmet, position: .start, targets: []), square, name)
                if let target = camera.square(onBoard: helmet) {
                    XCTAssertEqual(camera.arenaSquare(at: helmet, position: .start, targets: [target]), target)
                }
            }
        }
    }

    func testBishopHeadAndTileBehindItRemainSelectable() throws {
        let look = GrunwaldLook.oversized
        let position = try XCTUnwrap(Position(fen: "4k3/1b6/8/8/8/8/6B1/4K3 b - - 0 1"))
        // Head joints in the first idle frame, with each army facing the other.
        let bishops: [(String, SIMD3<Float>)] = [("b7", [0.031, 1.630, 0.025]), ("g2", [-0.020, 1.579, -0.067])]
        for yaw: Float in [0, .pi] {
            let rot = simd_quatf(angle: yaw, axis: [0, 1, 0]) * simd_quatf(angle: -look.pitch, axis: [1, 0, 0])
            let lens = look.lens(orbit: look.orbitDistance, pitch: look.pitch, yaw: yaw)
            let eye = rot.act([0, 0, lens.distance]) + look.initialFocus(yaw: yaw) + [lens.offsetX, 0, 0]
            let camera = BoardProjection(origin: eye, rotation: rot, width: 430, height: 932, horizontalFOV: lens.fov)
            for (name, head) in bishops {
                let square = try XCTUnwrap(Square(name))
                let tap = try XCTUnwrap(camera.project(GrunwaldMotion.world(square) + head))
                let behind = try XCTUnwrap(camera.square(onBoard: tap))
                XCTAssertNotEqual(behind, square)
                XCTAssertEqual(camera.arenaSquare(at: tap, position: position, targets: []), square)
                XCTAssertEqual(camera.arenaSquare(at: tap, position: position, targets: [behind]), behind)
                let center = try XCTUnwrap(camera.project(GrunwaldMotion.world(behind)))
                XCTAssertEqual(camera.arenaSquare(at: center, position: position, targets: []), behind)
            }
        }
    }

    func testTapCanSwitchPieceAndCaptureAboveDestination() throws {
        let look = GrunwaldLook.oversized
        let rot = simd_quatf(angle: -look.pitch, axis: [1, 0, 0])
        let lens = look.lens(orbit: look.orbitDistance, pitch: look.pitch, yaw: 0)
        let eye = rot.act([0, 0, lens.distance]) + look.initialFocus(yaw: 0) + [lens.offsetX, 0, 0]
        let camera = BoardProjection(origin: eye,
                                     rotation: rot, width: 402, height: 874, horizontalFOV: look.fov)
        let position = Position(fen: "4k3/8/8/3q4/4P3/8/4P3/4K3 w - - 0 1")!
        let targets = Set([Square("d5")!, Square("e5")!])
        for (name, height) in [("d5", Float(1.86)), ("e1", 1.80), ("e2", 0.97)] {
            let sq = Square(name)!
            let tap = try XCTUnwrap(camera.project(GrunwaldMotion.world(sq) + [0, height, 0]))
            XCTAssertEqual(camera.arenaSquare(at: tap, position: position, targets: targets), sq)
        }
    }
}
