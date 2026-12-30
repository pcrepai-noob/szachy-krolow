import XCTest
import simd
import ChessCore
@testable import GameFlow

final class OversizedTests: XCTestCase {
    private func projection(_ look: GrunwaldLook = .legacyD, sign: Float,
                            width: Float = 402, height: Float = 874) -> BoardProjection {
        let yaw: Float = sign == 1 ? 0 : .pi
        let rotation = simd_quatf(angle: yaw, axis: [0,1,0]) * simd_quatf(angle: -look.pitch, axis: [1,0,0])
        let lens = look.lens(orbit: look.orbitDistance, pitch: look.pitch, yaw: yaw)
        let focus = look.initialFocus(yaw: yaw) + SIMD3(lens.offsetX, 0, 0)
        return BoardProjection(origin: rotation.act([0,0,lens.distance]) + focus, rotation: rotation,
                               width: width, height: height, horizontalFOV: lens.fov)
    }

    func testArenaFillsMoreOfThePhoneAtTheSameTiltFromBothSides() throws {
        let arena = GrunwaldLook.oversized
        XCTAssertEqual(arena.pitch, GrunwaldLook.legacyD.pitch)
        for sign: Float in [1, -1] {
            let current = projection(arena, sign: sign, width: 430, height: 932)
            func width(at z: Float) throws -> Float {
                let left = try XCTUnwrap(current.project([-4, 0, sign * z]))
                let right = try XCTUnwrap(current.project([4, 0, sign * z]))
                return abs(right.x - left.x)
            }
            let near = try width(at: 4), far = try width(at: -4)
            let bottom = try XCTUnwrap(current.project([0, 0, sign * 4])).y
            let top = try XCTUnwrap(current.project([0, 0, -sign * 4])).y
            XCTAssertGreaterThan(near, 407)
            XCTAssertGreaterThan(far, 390)
            XCTAssertGreaterThan(bottom - top, 342)
            XCTAssertGreaterThan(near, far)
            // Outer shield edges across the idle clip and the nearest rank digit.
            for edge: SIMD3<Float> in [[-4.17, 1.357, 3.355], [-4.171, 1.354, 3.219],
                                       [3.983, 1.385, 3.626], [4.20, 0.008, 3.55]] {
                let point = try XCTUnwrap(current.project(edge * [sign, 1, sign]))
                XCTAssertTrue((0.5...429.5).contains(point.x), "\(edge) is out of frame")
            }
        }
    }

    func testAllChaptersShareTheApprovedArenaProjection() throws {
        for id in ["cedynia-972", "niemcza-1017", "krakow-1345", "orsza-1514", "wieden-1683"] {
            let look = GrunwaldLook.forChapter(id, selection: "D")
            for sign: Float in [1,-1] {
                let lens = projection(look, sign: sign)
                let approved = projection(.oversized, sign: sign)
                for corner: SIMD3<Float> in [[-4,0,4], [4,0,-4], [4,0,4], [-4,0,-4]] {
                    let projected = try XCTUnwrap(lens.project(corner))
                    XCTAssertEqual(projected, approved.project(corner), id)
                }
            }
        }
    }

    func testWholeGridAtBothEdgesAndFromBothSides() throws {
        var sizes: [(Float, Float)] = [320,375,430,1290].map { ($0, $0 * 1.1) }
        sizes += [(375,667), (402,874), (440,956), (402,523.7)]
        for sign: Float in [1,-1] {
            for (w, h) in sizes {
                let lens = projection(sign: sign, width: w, height: h)
                func inFrame(_ world: SIMD3<Float>) throws -> SIMD2<Float> {
                    let p = try XCTUnwrap(lens.project(world))
                    XCTAssertTrue((0...w).contains(p.x) && (0...h).contains(p.y), "\(world) → \(p)")
                    return p
                }
                var widest: Float = 0
                for z in -4...4 {
                    let row = try (-4...4).map { try inFrame([Float($0),0,Float(z)]) }
                    widest = max(widest, abs(row[8].x - row[0].x) / w)
                }
                XCTAssertTrue((0.94...0.98).contains(widest), "\(widest)")
                for i in 0..<64 {
                    let center = SIMD3<Float>(Float(i % 8) - 3.5, 0, 3.5 - Float(i / 8))
                    for side in [Side.white, .black] {
                        for role in PieceKind.allCases {
                            let size = OversizedPiece.legacySize(role, side: side)
                            for x in [-size.x/2, size.x/2] {
                                for z in [-size.z/2, size.z/2] {
                                    for y: Float in [0, size.y + OversizedPiece.baseHeight] {
                                        _ = try inFrame(center + [x,y,z])
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    func testDMatchesPartia002PerspectiveAndPlacement() throws {
        // P002, 900 × 1600 px. The near edge spans x=27...873 at y=1202,
        // the far edge x=93...815 at y=522. Tolerance: three percentage points.
        for sign: Float in [1,-1] {
            let lens = projection(sign: sign)
            let n = try XCTUnwrap(lens.project([4,0,4*sign]))
            let f = try XCTUnwrap(lens.project([4,0,-4*sign]))
            let near = abs(n.x - (try XCTUnwrap(lens.project([-4,0,4*sign]))).x)
            let far = abs(f.x - (try XCTUnwrap(lens.project([-4,0,-4*sign]))).x)
            XCTAssertEqual(near / 402, 0.940, accuracy: 0.03)
            XCTAssertEqual(far / 402, 0.802, accuracy: 0.03)
            XCTAssertEqual(far / near, 0.853, accuracy: 0.03)
            XCTAssertEqual((n.y - f.y) / near, 0.804, accuracy: 0.03)
            XCTAssertEqual((n.y + f.y) / (2 * 874), 0.539, accuracy: 0.03)
        }
    }

    func testDMiddleRankAxesAtLeastTwiceAsTall() throws {
        let rotation = simd_quatf(angle: -1.456, axis: [1,0,0])
        let old = BoardProjection(origin: rotation.act([0,0,120]) + [0,0,-0.18], rotation: rotation,
                                  width: 402, height: 874, horizontalFOV: 3.9197595)
        for sign: Float in [1,-1] {
            let lens = projection(sign: sign)
            for role in [PieceKind.pawn, .king] {
                let base = OversizedPiece.baseHeight
                let top = base + OversizedPiece.legacySize(role).y
                func axis(_ camera: BoardProjection, z: Float) throws -> Float {
                    let feet = try XCTUnwrap(camera.project([0.5,base,z]))
                    let tip = try XCTUnwrap(camera.project([0.5,top,z]))
                    return feet.y - tip.y
                }
                for z: Float in [0.5,-0.5] {
                    XCTAssertGreaterThanOrEqual(try axis(lens, z: sign*z), 2 * (try axis(old, z: z)), "\(role) z=\(z)")
                }
            }
        }
    }

    func testPanoramaAndPinchReachNormalLensContinuously() {
        let d = GrunwaldLook.oversized
        for sign: Float in [0,.pi] {
            let start = d.lens(orbit: d.orbitDistance, pitch: d.pitch, yaw: sign)
            XCTAssertEqual(start.distance,d.distance,accuracy:0.001)
            XCTAssertEqual(start.fov,d.fov,accuracy:0.001)
            var last: Float = 0
            for i in 0...240 {
                let t = 1 - abs(Float(i)/120 - 1)
                let l = d.lens(orbit: 23 + 5.5*t, pitch: d.pitch + (0.38-d.pitch)*t, yaw: sign+0.1*t)
                let span = l.distance * 2 * tan(l.fov * .pi / 360)
                if i > 0 { XCTAssertLessThan(abs(span-last),0.1) }
                last = span
                if i == 120 {
                    XCTAssertEqual(l.board,0)
                    XCTAssertEqual(l.distance,28.5)
                    XCTAssertEqual(l.fov,23.8,accuracy:0.001)
                }
                if i == 240 {
                    XCTAssertEqual(l.board,1)
                    XCTAssertEqual(l.distance,start.distance)
                    XCTAssertEqual(l.fov,start.fov)
                }
            }
            XCTAssertEqual(d.lens(orbit: 10, pitch: d.pitch, yaw: sign).board, 0)
        }
    }

    func testDMapsEveryCornerInsideEverySquareBothWays() throws {
        for sign: Float in [1,-1] {
            let lens = projection(sign: sign, width: 430, height: 932)
            for i in 0..<64 {
                let sq = Square(file: i % 8, rank: i / 8)!
                for dx: Float in [-0.48,0,0.48] {
                    for dz: Float in [-0.48,0,0.48] {
                        let point = try XCTUnwrap(lens.project([Float(sq.file)-3.5+dx,0,3.5-Float(sq.rank)+dz]))
                        XCTAssertEqual(lens.square(onBoard: point),sq)
                    }
                }
            }
        }
    }

    func testDFarRankTouchSizeOnSmallScreen() throws {
        for sign: Float in [1,-1] {
            let lens = projection(sign: sign, width: 375, height: 667)
            for file in 0..<8 {
                let x = Float(file) - 3.5
                // TABELA §6 measures width through the centre and depth from edge to edge.
                let l = try XCTUnwrap(lens.project([x-0.5,0,-3.5*sign]))
                let r = try XCTUnwrap(lens.project([x+0.5,0,-3.5*sign]))
                let n = try XCTUnwrap(lens.project([x,0,-3*sign]))
                let f = try XCTUnwrap(lens.project([x,0,-4*sign]))
                XCTAssertGreaterThanOrEqual(abs(r.x - l.x), 38)
                XCTAssertGreaterThanOrEqual(n.y - f.y, 31)
            }
        }
    }

    func testDCastlingClearanceBeyondBackRank() throws {
        for sign: Float in [1, -1] {
            let lens = projection(sign: sign, width: 430, height: 932)
            for rank in [0, 7] {
                for step in 0...48 {
                    let z = Float(3.5) - Float(rank) + MovePlan.castlingOffset(rank: rank, progress: Float(step)/48)
                    for edge: Float in [-0.5, 0.5] {
                        for y: Float in [0, OversizedPiece.legacySize(.rook).y + OversizedPiece.baseHeight] {
                            let p = try XCTUnwrap(lens.project([0,y,z+edge]))
                            XCTAssertLessThan(abs(p.y-466), 215 * OversizedPiece.castlingFrame)
                        }
                    }
                }
            }
        }
    }

    func testPromotionAndCastlingUseTheSameGeometry() throws {
        let castle = try XCTUnwrap(Position(fen: "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1"))
        var game = Game(start: castle)
        for uci in ["e1g1","e8c8"] { try game.play(XCTUnwrap(Move(uci: uci))) }
        for (square, kind) in [("g1",PieceKind.king),("f1",.rook),("c8",.king),("d8",.rook)] {
            XCTAssertEqual(game.position[Square(square)!]?.kind, kind)
        }
        for (piece,role) in [("q",PieceKind.queen),("n",.knight),("b",.bishop),("r",.rook)] {
            var next = Game(start: try XCTUnwrap(Position(fen: "7k/P7/8/8/8/8/8/K7 w - - 0 1")))
            try next.play(XCTUnwrap(Move(uci:"a7a8" + piece)))
            XCTAssertEqual(next.position[Square("a8")!]?.kind,role)
            let size = OversizedPiece.legacySize(role)
            XCTAssertLessThan(size.x,1)
            XCTAssertLessThan(size.z,1)
        }
    }
}
