import Foundation
import simd

enum Theme: Int {
    case coast = 0, canyon, harbor
}

struct StageDef {
    let name: String
    let jp: String
    let theme: Theme
    /// Control points (x, height, z) in meters before `scale` is applied to x/z.
    let points: [SIMD3<Float>]
    let scale: Float
    /// Speed factor of the 7 rivals (pole position first).
    let skills: [Float]
}

/// Input rows are [x, z, height] to match the tuning prototype.
private func pts(_ a: [[Float]]) -> [SIMD3<Float>] {
    a.map { SIMD3<Float>($0[0], $0[2], $0[1]) }
}

let STAGES: [StageDef] = [
    StageDef(name: "SUNNY COAST", jp: "サニーコースト", theme: .coast,
             points: pts([[0,0,0],[420,0,0],[640,60,4],[760,220,8],[700,400,10],[540,440,8],[430,380,5],
                          [320,440,2],[340,620,0],[220,740,2],[20,700,6],[-120,560,10],[-170,360,6],[-130,160,2]]),
             scale: 1.4,
             skills: [0.94, 0.93, 0.92, 0.91, 0.90, 0.89, 0.88]),
    StageDef(name: "CANYON DUSK", jp: "キャニオンダスク", theme: .canyon,
             points: pts([[0,0,0],[380,-20,10],[560,80,22],[520,260,30],[360,280,26],[300,420,18],[420,560,12],
                          [380,720,8],[180,760,14],[60,620,20],[-80,700,16],[-240,600,8],[-200,380,4],[-260,220,2],[-140,60,0]]),
             scale: 1.5,
             skills: [0.985, 0.975, 0.965, 0.955, 0.945, 0.93, 0.92]),
    StageDef(name: "NEON HARBOR", jp: "ネオンハーバー", theme: .harbor,
             points: pts([[0,0,0],[300,0,0],[420,80,2],[380,200,4],[500,300,6],[620,260,6],[700,380,4],[600,540,2],
                          [420,520,0],[300,620,0],[140,560,4],[160,400,6],[0,340,4],[-140,420,2],[-220,260,0],[-140,80,0]]),
             scale: 1.5,
             skills: [1.02, 1.01, 1.0, 0.99, 0.975, 0.96, 0.95]),
]

@inline(__always) func flatDist(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
    let d = b - a
    return (d.x * d.x + d.z * d.z).squareRoot()
}

@inline(__always) func flatDir(_ v: SIMD3<Float>) -> SIMD3<Float> {
    simd_normalize(SIMD3<Float>(v.x, 0, v.z))
}

@inline(__always) func sgn(_ x: Float) -> Float { x > 0 ? 1 : (x < 0 ? -1 : 0) }
@inline(__always) func clampf(_ v: Float, _ a: Float, _ b: Float) -> Float { min(max(v, a), b) }

/// Closed circuit sampled every `ds` meters along its center line.
/// `right` is horizontal; positive lateral offset is to the driver's right.
/// `kappa` is signed curvature in 1/m, positive for a right-hand corner.
final class TrackData {
    static let ds: Float = 2
    let count: Int
    let length: Float
    private(set) var pos: [SIMD3<Float>] = []
    private(set) var fwd: [SIMD3<Float>] = []
    private(set) var right: [SIMD3<Float>] = []
    private(set) var kappa: [Float] = []
    let minY: Float

    struct Frame {
        var p: SIMD3<Float>
        var f: SIMD3<Float>
        var r: SIMD3<Float>
    }

    init(def: StageDef) {
        let cp = def.points.map { SIMD3<Float>($0.x * def.scale, $0.y, $0.z * def.scale) }
        let n = cp.count
        var dense: [SIMD3<Float>] = []
        dense.reserveCapacity(n * 60)
        for i in 0..<n {
            let p0 = cp[(i - 1 + n) % n], p1 = cp[i], p2 = cp[(i + 1) % n], p3 = cp[(i + 2) % n]
            for k in 0..<60 { dense.append(TrackData.catmull(p0, p1, p2, p3, Float(k) / 60)) }
        }
        let ds = TrackData.ds
        var out: [SIMD3<Float>] = [dense[0]]
        var acc: Float = 0
        for i in 1...dense.count {
            var a = dense[i - 1]
            let b = dense[i % dense.count]
            var seg = flatDist(a, b)
            while acc + seg >= ds && seg > 0 {
                let t = (ds - acc) / seg
                let p = a + (b - a) * t
                out.append(p)
                seg -= (ds - acc)
                a = p
                acc = 0
            }
            acc += seg
        }
        if flatDist(out[out.count - 1], out[0]) < ds * 0.5 { out.removeLast() }
        // Start/finish line ~130 m into the first (long, straight) section so the grid sits on a straight.
        let shift = 65
        out = Array(out[shift...]) + Array(out[..<shift])

        count = out.count
        length = Float(count) * ds
        pos = out
        minY = out.map { $0.y }.min() ?? 0

        let up = SIMD3<Float>(0, 1, 0)
        for i in 0..<count {
            let a = out[(i - 1 + count) % count], b = out[(i + 1) % count]
            let f = simd_normalize(b - a)
            fwd.append(f)
            right.append(simd_normalize(simd_cross(flatDir(f), up)))
        }
        var k = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let f1 = flatDir(fwd[(i - 1 + count) % count]), f2 = flatDir(fwd[(i + 1) % count])
            let c = simd_cross(f1, f2).y
            k[i] = -asin(clampf(c, -1, 1)) / (2 * ds)
        }
        kappa = (0..<count).map { i in
            var s: Float = 0
            for j in -5...5 { s += k[(i + j + count) % count] }
            return s / 11
        }
    }

    static func catmull(_ p0: SIMD3<Float>, _ p1: SIMD3<Float>, _ p2: SIMD3<Float>, _ p3: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
        func d(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { max(flatDist(a, b).squareRoot(), 1e-4) }
        let t0: Float = 0
        let t1 = t0 + d(p0, p1)
        let t2 = t1 + d(p1, p2)
        let t3 = t2 + d(p2, p3)
        let tt = t1 + (t2 - t1) * t
        func lp(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ ta: Float, _ tb: Float) -> SIMD3<Float> {
            a * ((tb - tt) / (tb - ta)) + b * ((tt - ta) / (tb - ta))
        }
        let a1 = lp(p0, p1, t0, t1), a2 = lp(p1, p2, t1, t2), a3 = lp(p2, p3, t2, t3)
        let b1 = lp(a1, a2, t0, t2), b2 = lp(a2, a3, t1, t3)
        return lp(b1, b2, t1, t2)
    }

    func wrap(_ s: Float) -> Float {
        let r = s.truncatingRemainder(dividingBy: length)
        return r < 0 ? r + length : r
    }

    func index(_ s: Float) -> Int { min(count - 1, Int(wrap(s) / TrackData.ds)) }

    func curvature(at s: Float) -> Float { kappa[index(s)] }

    /// Shortest signed distance a - b along the loop.
    func delta(_ a: Float, _ b: Float) -> Float {
        var d = (a - b).truncatingRemainder(dividingBy: length)
        if d > length / 2 { d -= length } else if d < -length / 2 { d += length }
        return d
    }

    func frame(at s: Float) -> Frame {
        let fi = wrap(s) / TrackData.ds
        let i = min(count - 1, Int(fi))
        let j = (i + 1) % count
        let t = SIMD3<Float>(repeating: fi - Float(i))
        return Frame(p: simd_mix(pos[i], pos[j], t),
                     f: simd_normalize(simd_mix(fwd[i], fwd[j], t)),
                     r: simd_normalize(simd_mix(right[i], right[j], t)))
    }

    /// Local frame matrix at sample i: x = right, y = up (follows slope), z = backwards (-forward).
    func matrix(at s: Float, d: Float = 0, lift: Float = 0) -> simd_float4x4 {
        let fr = frame(at: s)
        let z = -fr.f
        let y = simd_normalize(simd_cross(z, fr.r))
        let p = fr.p + fr.r * d + SIMD3<Float>(0, lift, 0)
        return simd_float4x4(columns: (SIMD4<Float>(fr.r, 0), SIMD4<Float>(y, 0), SIMD4<Float>(z, 0), SIMD4<Float>(p, 1)))
    }
}
