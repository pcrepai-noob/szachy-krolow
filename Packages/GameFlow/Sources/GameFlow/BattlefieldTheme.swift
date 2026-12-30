import Foundation

public struct BattlefieldTheme: Codable, Identifiable, Sendable {
    public struct Sun: Codable, Sendable {
        public let color: SIMD3<Float>
        public let intensity: Float
        public let from: SIMD3<Float>
    }

    public struct Fog: Codable, Sendable {
        public let color: SIMD3<Float>
        public let strength: Float
    }

    public let id: String
    public let name: String
    public let order: Int
    public let sky: String
    public let sun: Sun
    public let ibl: Float
    public let fog: Fog
    public let groundY: Float
    public let fires: [SIMD3<Float>]
    public let scenery: String?
    public let pieceMeasurements: [String: OversizedPiece.Measurements]?
    private var directory: URL?

    private enum CodingKeys: String, CodingKey {
        case id, name, order, sky, sun, ibl, fog, groundY, fires, scenery, pieceMeasurements
    }

    public func resourceURL(_ name: String) -> URL? {
        directory?.appendingPathComponent(name)
    }

    public static func selected(id: String, in themes: [Self]) -> Self? {
        themes.first(where: { $0.id == id }) ?? themes.first
    }

    public static func load(from directory: URL?) -> [Self] {
        let files = FileManager.default
        guard let directory,
              let folders = try? files.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey],
                                                          options: [.skipsHiddenFiles]) else { return [] }
        return folders.compactMap { folder -> Self? in
            guard (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                  let data = try? Data(contentsOf: folder.appendingPathComponent("theme.json")),
                  var theme = try? JSONDecoder().decode(Self.self, from: data),
                  theme.id == folder.lastPathComponent, !theme.name.isEmpty,
                  theme.sun.intensity.isFinite, theme.sun.intensity >= 0,
                  theme.ibl.isFinite, theme.groundY.isFinite,
                  theme.fog.strength.isFinite, theme.fog.strength >= 0,
                  validColor(theme.sun.color), validColor(theme.fog.color),
                  finite(theme.sun.from), theme.sun.from != .zero,
                  theme.fires.allSatisfy({ finite($0) }),
                  theme.pieceMeasurements?.values.allSatisfy({
                      finite($0.soles) && finite($0.span) && $0.span.min() > 0
                  }) != false else { return nil }
            theme.directory = folder
            let resources = [theme.sky] + (theme.scenery.map { [$0] } ?? [])
            guard resources.allSatisfy({ name in
                guard !name.isEmpty, let url = theme.resourceURL(name) else { return false }
                return (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            }) else { return nil }
            return theme
        }.sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }
    }

    private static func finite(_ vector: SIMD3<Float>) -> Bool {
        vector.x.isFinite && vector.y.isFinite && vector.z.isFinite
    }

    private static func validColor(_ color: SIMD3<Float>) -> Bool {
        finite(color) && (0...1).contains(color.x) && (0...1).contains(color.y) && (0...1).contains(color.z)
    }
}
