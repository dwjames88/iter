import Foundation

public enum StateOutlinesError: Error, Equatable, Sendable {
    /// `Regions/state-outlines.bin` is not in this module's bundle.
    case missing
    /// The table is unreadable, is not the layout `Tools/regions/build-state-outlines.mjs` writes, or holds a count, offset or
    /// coordinate that does not fit it.
    case malformed
}

/// The 50 states and DC as outlines, from the Census Bureau's 2025 cartographic boundary file at 1:5,000,000 (see
/// Resources/Regions/state-outlines.json), bundled so that a coordinate's state never needs the network.
public struct StateOutlines: Sendable {
    /// The two-letter USPS code of the state whose outline contains the coordinate; failing that, of the nearest outline within
    /// two kilometres (coasts, and the gaps and drift of a generalised file); otherwise nil, which is outside the US, or a
    /// territory, or a coordinate that is not finite, or beyond ±90 latitude or ±180 longitude (not wrapped: that would be a guess).
    ///
    /// A point exactly on a line belongs to the state east of it, or north of it on an east-west line. The point is first rounded to
    /// the table's grid (a hundred-thousandth of a degree, about a metre), and the test is exact integer arithmetic, so the answer
    /// does not depend on floating point. Throws only when the bundled table cannot be read; it is read once, on the first call.
    public static func stateCode(latitude: Double, longitude: Double) throws -> String? {
        try bundled.get().code(latitude: latitude, longitude: longitude)
    }

    /// Metres. Against the 1:500,000 file, a land point can fall up to about 1.8 km outside every outline of the 1:5,000,000 one
    /// (measured in the header of Tools/regions/build-state-outlines.mjs).
    private static let tolerance = 2_000.0
    private static let metresPerDegree = 111_195.0
    private static let scale = 100_000.0

    private static let bundled: Result<StateOutlines, StateOutlinesError> = {
        guard let url = Bundle.module.url(forResource: "state-outlines", withExtension: "bin", subdirectory: "Regions"),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return .failure(.missing) }
        do {
            return .success(try StateOutlines(data: data))
        } catch {
            return .failure(.malformed)
        }
    }()

    /// One closed ring: its box, and where its vertices start in `words` (x, y pairs).
    private struct Ring: Sendable {
        let minX: Int, minY: Int, maxX: Int, maxY: Int
        let start: Int
        let count: Int

        /// The ring whose header is at `at`, or nil unless all of it is in `words`, it is closed, its vertices are in its box and its
        /// box is on the earth. That bounds every product in `contains` by 6.5e14, far below Int's 9.2e18.
        static func read(_ words: [Int32], at: Int) -> Ring? {
            guard at + 5 <= words.count, words[at + 4] >= 4, at + 5 + 2 * Int(words[at + 4]) <= words.count else { return nil }
            let ring = Ring(minX: Int(words[at]), minY: Int(words[at + 1]), maxX: Int(words[at + 2]), maxY: Int(words[at + 3]),
                            start: at + 5, count: Int(words[at + 4]))
            guard ring.minX >= -18_000_000, ring.maxX <= 18_000_000, ring.minY >= -9_000_000, ring.maxY <= 9_000_000,
                  words[ring.start] == words[ring.start + 2 * ring.count - 2],
                  words[ring.start + 1] == words[ring.start + 2 * ring.count - 1] else { return nil }
            for v in 0..<ring.count {
                let x = Int(words[ring.start + 2 * v]), y = Int(words[ring.start + 2 * v + 1])
                guard x >= ring.minX, x <= ring.maxX, y >= ring.minY, y <= ring.maxY else { return nil }
            }
            return ring
        }
    }

    private struct State: Sendable {
        let code: String
        let rings: [Ring]
    }

    private let words: [Int32]
    private let states: [State]

    /// Reads the layout described in Tools/regions/build-state-outlines.mjs: little-endian Int32 words, as on every Apple platform.
    /// Throws `.malformed` for anything that is not that layout, whatever the words say, so that a corrupt or hostile table cannot trap.
    init(data: Data) throws {
        guard data.count >= 12, data.count % 4 == 0 else { throw StateOutlinesError.malformed }
        let words = [Int32](unsafeUninitializedCapacity: data.count / 4) { buffer, count in
            count = data.copyBytes(to: buffer) / 4
        }
        guard words[0] == 1, Double(words[1]) == Self.scale, words[2] > 0 else { throw StateOutlinesError.malformed }
        var states: [State] = []
        var at = 3
        for _ in 0..<Int(words[2]) {
            guard at + 2 <= words.count, words[at + 1] > 0, [words[at] >> 8, words[at] & 0xFF].allSatisfy({ (65...90).contains($0) }) else {
                throw StateOutlinesError.malformed
            }
            var rings: [Ring] = []
            var k = at + 2
            for _ in 0..<Int(words[at + 1]) {
                guard let ring = Ring.read(words, at: k) else { throw StateOutlinesError.malformed }
                rings.append(ring)
                k = ring.start + 2 * ring.count
            }
            let letters = [UInt8(words[at] >> 8), UInt8(words[at] & 0xFF)]
            states.append(State(code: String(decoding: letters, as: UTF8.self), rings: rings))
            at = k
        }
        guard at == words.count else { throw StateOutlinesError.malformed }
        self.words = words
        self.states = states
    }

    func code(latitude: Double, longitude: Double) -> String? {
        guard latitude.isFinite, longitude.isFinite, abs(latitude) <= 90, abs(longitude) <= 180 else { return nil }
        let x = Int((longitude * Self.scale).rounded()), y = Int((latitude * Self.scale).rounded())
        for state in states {
            var inside = false
            for ring in state.rings {
                guard x >= ring.minX, x <= ring.maxX, y >= ring.minY, y <= ring.maxY, contains(ring, x: x, y: y) else { continue }
                inside.toggle()
            }
            if inside { return state.code }
        }
        let metresPerY = Self.metresPerDegree / Self.scale
        let latitudeRadians = Double(y) / Self.scale * Double.pi / 180
        let metresPerX = metresPerY * cos(latitudeRadians)
        let reachX = Self.tolerance / metresPerX, reachY = Self.tolerance / metresPerY
        let px = Double(x), py = Double(y)
        var best = Self.tolerance * Self.tolerance
        var nearest: String?
        for state in states {
            for ring in state.rings {
                guard px >= Double(ring.minX) - reachX, px <= Double(ring.maxX) + reachX,
                      py >= Double(ring.minY) - reachY, py <= Double(ring.maxY) + reachY else { continue }
                let squared = squaredDistance(to: ring, x: x, y: y, metresPerX: metresPerX, metresPerY: metresPerY)
                if squared < best {
                    best = squared
                    nearest = state.code
                }
            }
        }
        return nearest
    }

    /// Even-odd crossing test of a ray towards +x, on integers, so that every point belongs to exactly one of two rings that share an
    /// edge. A ring inside another ring of its state is a hole (or an island in one), with no flag.
    private func contains(_ ring: Ring, x: Int, y: Int) -> Bool {
        var inside = false
        var xj = Int(words[ring.start]), yj = Int(words[ring.start + 1])
        for k in 1..<ring.count {
            let xi = Int(words[ring.start + 2 * k]), yi = Int(words[ring.start + 2 * k + 1])
            if (yi > y) != (yj > y) {
                // x < xi + (xj - xi) * (y - yi) / (yj - yi), multiplied through by the sign of (yj - yi).
                let left = (x - xi) * (yj - yi), right = (xj - xi) * (y - yi)
                if (yj > yi ? left < right : left > right) { inside.toggle() }
            }
            (xj, yj) = (xi, yi)
        }
        return inside
    }

    /// Squared metres from the point to the nearest edge of the ring, on a plane scaled to metres at the point's latitude.
    private func squaredDistance(to ring: Ring, x: Int, y: Int, metresPerX: Double, metresPerY: Double) -> Double {
        var best = Double.infinity
        var ax = Double(Int(words[ring.start]) - x) * metresPerX, ay = Double(Int(words[ring.start + 1]) - y) * metresPerY
        for k in 1..<ring.count {
            let bx = Double(Int(words[ring.start + 2 * k]) - x) * metresPerX
            let by = Double(Int(words[ring.start + 2 * k + 1]) - y) * metresPerY
            let dx = bx - ax, dy = by - ay
            let length = dx * dx + dy * dy
            let along = length > 0 ? min(1, max(0, -(ax * dx + ay * dy) / length)) : 0
            let px = ax + along * dx, py = ay + along * dy
            best = min(best, px * px + py * py)
            (ax, ay) = (bx, by)
        }
        return best
    }
}
