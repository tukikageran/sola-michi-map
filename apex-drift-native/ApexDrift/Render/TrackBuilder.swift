import Foundation
import RealityKit
import simd

/// Builds the circuit geometry (road, curbs, run-off, walls, terrain, sea) and theme scenery as a few batched meshes.
@MainActor enum TrackBuilder {
    static let wallD: Float = 9.5
    static let wallT: Float = 0.4
    static let wallH: Float = 1.05

    static func build(track: TrackData, theme: Theme) throws -> Entity {
        let root = Entity()
        let n = track.count
        let ds = TrackData.ds
        let up = SIMD3<Float>(0, 1, 0)
        let baseY = track.minY - (theme == .canyon ? 8 : 3)
        let night = theme == .harbor

        func P(_ i: Int, _ d: Float, _ lift: Float = 0) -> SIMD3<Float> {
            let k = ((i % n) + n) % n
            return track.pos[k] + track.right[k] * d + up * lift
        }
        func strip(_ b: inout MeshBatch, mat: UInt32 = 0, include: (Int) -> Bool = { _ in true },
                   _ pa: (Int) -> SIMD3<Float>, _ pb: (Int) -> SIMD3<Float>, u: (Float, Float) = (0, 1), vScale: Float) {
            for i in 0..<n where include(i) {
                let j = i + 1
                let v0 = Float(i) * ds / vScale, v1 = Float(j) * ds / vScale
                b.quad(pa(i), pb(i), pb(j), pa(j), mat: mat,
                       uv: (SIMD2(u.0, v0), SIMD2(u.1, v0), SIMD2(u.1, v1), SIMD2(u.0, v1)))
            }
        }
        func add(_ b: MeshBatch, _ mats: [RealityKit.Material], _ name: String) throws {
            guard !b.isEmpty else { return }
            root.addChild(ModelEntity(mesh: try b.resource(name: name), materials: mats))
        }
        func tex(_ img: CGImage) -> TextureResource? { Mat.texture(img) }

        // corner strength around a sample (for curbs, inner terrain width and chevrons)
        let cu: [Float] = (0..<n).map { i in
            var m: Float = 0
            for j in stride(from: -6, through: 6, by: 2) { m = max(m, abs(track.kappa[(i + j + n) % n])) }
            return m * RaceSim.ku
        }
        func innerLimit(_ i: Int, side: Float) -> Float {
            var m: Float = 0
            for j in stride(from: -12, through: 12, by: 3) { m = max(m, track.kappa[(i + j + n) % n] * side) }
            return m > 0 ? min(42, 0.8 / m) : 42
        }

        // MARK: road surface, run-off, curbs
        var road = MeshBatch()
        strip(&road, { P($0, -RaceSim.hw) }, { P($0, RaceSim.hw) }, vScale: 20)
        try add(road, [Mat.pbr(.white, rough: 0.82, tex: tex(Tex.asphalt(theme)))], "road")

        var run = MeshBatch()
        strip(&run, { P($0, -wallD, -0.01) }, { P($0, -RaceSim.hw + 0.02, -0.01) }, u: (0, 0.6), vScale: 4)
        strip(&run, { P($0, RaceSim.hw - 0.02, -0.01) }, { P($0, wallD, -0.01) }, u: (0, 0.6), vScale: 4)
        try add(run, [Mat.pbr(.white, rough: 0.9, tex: tex(Tex.runoff(theme)))], "runoff")

        var curb = MeshBatch()
        let curvy: (Int) -> Bool = { cu[$0] >= 1.4 }
        strip(&curb, include: curvy, { P($0, -RaceSim.hw - 1.2, 0.0) }, { P($0, -RaceSim.hw + 0.05, 0.035) }, vScale: 6)
        strip(&curb, include: curvy, { P($0, RaceSim.hw - 0.05, 0.035) }, { P($0, RaceSim.hw + 1.2, 0.0) }, vScale: 6)
        try add(curb, [Mat.pbr(.white, rough: 0.55, tex: tex(Tex.curb(theme)))], "curb")

        // MARK: walls (the reason there is no course-out)
        var wall = MeshBatch()
        let wd = wallD, wo = wallD + wallT, wh = wallH
        strip(&wall, { P($0, wd, -0.05) }, { P($0, wd, wh) }, vScale: 4)                         // right inner
        strip(&wall, { P($0, -wd, wh) }, { P($0, -wd, -0.05) }, u: (1, 0), vScale: 4)             // left inner
        strip(&wall, { P($0, wd, wh) }, { P($0, wo, wh) }, u: (0.95, 1), vScale: 4)               // right top
        strip(&wall, { P($0, -wo, wh) }, { P($0, -wd, wh) }, u: (1, 0.95), vScale: 4)             // left top
        strip(&wall, { P($0, wo, wh) }, { P($0, wo, -0.4) }, u: (1, 0), vScale: 4)                // right outer
        strip(&wall, { P($0, -wo, -0.4) }, { P($0, -wo, wh) }, vScale: 4)                         // left outer
        try add(wall, [Mat.pbr(.white, rough: 0.75, tex: tex(Tex.concrete(theme)))], "wall")

        var band = MeshBatch()
        for side: Float in [-1, 1] {
            let d = (wd - 0.01) * side
            for m: UInt32 in [0, 1] {
                let inc: (Int) -> Bool = { (($0 / 2) % 2 == 0) == (m == 0) }
                if side > 0 { strip(&band, mat: m, include: inc, { P($0, d, 0.55) }, { P($0, d, 0.88) }, vScale: 4) }
                else { strip(&band, mat: m, include: inc, { P($0, d, 0.88) }, { P($0, d, 0.55) }, vScale: 4) }
            }
        }
        let bandMats: [RealityKit.Material]
        switch theme {
        case .coast: bandMats = [Mat.pbr(rgb(0xD8302A), rough: 0.5), Mat.pbr(rgb(0xF4F4F4), rough: 0.5)]
        case .canyon: bandMats = [Mat.pbr(rgb(0xF2C230), rough: 0.5), Mat.pbr(rgb(0x1D1D1D), rough: 0.5)]
        case .harbor: bandMats = [Mat.pbr(rgb(0x38E8FF), rough: 0.3, emissive: rgb(0x38E8FF), emissiveIntensity: 3),
                                  Mat.pbr(rgb(0xFF2EA6), rough: 0.3, emissive: rgb(0xFF2EA6), emissiveIntensity: 3)]
        }
        try add(band, bandMats, "band")

        // MARK: terrain banks down to the base plane, plus sea / ground plane
        var terrain = MeshBatch()
        func tuv(_ p: SIMD3<Float>) -> SIMD2<Float> { SIMD2(p.x / 12, p.z / 12) }
        func groundY(_ i: Int, _ d: Float, width: Float) -> Float {
            let t = clampf((abs(d) - wo) / max(1, width - wo), 0, 1)
            return track.pos[i % n].y + (baseY - track.pos[i % n].y) * (t * t * (3 - 2 * t)) - 0.4 * min(t * 4, 1)
        }
        for i in 0..<n {
            let j = i + 1
            for side: Float in [-1, 1] {
                let wi = innerLimit(i, side: side), wj = innerLimit(j, side: side)
                // profile across the bank: 4 rings from the wall foot to the base plane
                let ts: [Float] = [0, 0.25, 0.55, 1]
                var ringI: [SIMD3<Float>] = [], ringJ: [SIMD3<Float>] = []
                for t in ts {
                    let di = (wo + (wi - wo) * t) * side, dj = (wo + (wj - wo) * t) * side
                    var a = P(i, di); a.y = groundY(i, di, width: wi)
                    var b = P(j, dj); b.y = groundY(j % n, dj, width: wj)
                    if t == 0 { a.y = P(i, 0).y - 0.4; b.y = P(j, 0).y - 0.4 }
                    ringI.append(a); ringJ.append(b)
                }
                for k in 0..<(ts.count - 1) {
                    if side > 0 {
                        terrain.quad(ringI[k], ringI[k + 1], ringJ[k + 1], ringJ[k], mat: 0,
                                     uv: (tuv(ringI[k]), tuv(ringI[k + 1]), tuv(ringJ[k + 1]), tuv(ringJ[k])))
                    } else {
                        terrain.quad(ringI[k + 1], ringI[k], ringJ[k], ringJ[k + 1], mat: 0,
                                     uv: (tuv(ringI[k + 1]), tuv(ringI[k]), tuv(ringJ[k]), tuv(ringJ[k + 1])))
                    }
                }
            }
        }
        try add(terrain, [Mat.pbr(.white, rough: 0.95, tex: tex(Tex.ground(theme)))], "terrain")

        var center = SIMD3<Float>.zero
        for p in track.pos { center += p }
        center /= Float(n)
        var plane = MeshBatch()
        let S: Float = 6000, y = baseY - 0.3
        plane.quad([center.x - S, y, center.z + S], [center.x + S, y, center.z + S], [center.x + S, y, center.z - S], [center.x - S, y, center.z - S],
                   mat: 0, uv: (SIMD2(0, 0), SIMD2(600, 0), SIMD2(600, 600), SIMD2(0, 600)))
        let planeMat: PhysicallyBasedMaterial
        switch theme {
        case .coast: planeMat = Mat.pbr(rgb(0x1F6FA0), rough: 0.12, metal: 0, clearcoat: 1)
        case .canyon: planeMat = Mat.pbr(.white, rough: 0.95, tex: tex(Tex.ground(.canyon)))
        case .harbor: planeMat = Mat.pbr(rgb(0x070A18), rough: 0.08, clearcoat: 1)
        }
        try add(plane, [planeMat], "plane")

        // MARK: start line, gantry, grandstand
        var start = MeshBatch()
        let f0 = track.frame(at: -1), f1 = track.frame(at: 1)
        let lift = SIMD3<Float>(0, 0.015, 0)
        start.quad(f0.p - f0.r * RaceSim.hw + lift, f0.p + f0.r * RaceSim.hw + lift, f1.p + f1.r * RaceSim.hw + lift, f1.p - f1.r * RaceSim.hw + lift,
                   mat: 0, uv: (SIMD2(0, 0), SIMD2(1, 0), SIMD2(1, 1), SIMD2(0, 1)))
        try add(start, [Mat.pbr(.white, rough: 0.6, tex: tex(Tex.checker()))], "start")

        var gantry = MeshBatch()
        let gm = track.matrix(at: 14)
        for x: Float in [-10.8, 10.8] {
            gantry.box(gm * translation([x, 4.2, 0]), size: [0.9, 8.4, 0.9], mat: 0)
        }
        gantry.box(gm * translation([0, 7.6, 0]), size: [22.5, 0.4, 1.4], mat: 0)
        gantry.box(gm * translation([0, 9.0, 0]), size: [22.5, 0.3, 1.4], mat: 0)
        for x: Float in stride(from: -9, through: 9, by: 3) { gantry.box(gm * translation([x, 7.35, 0.75]), size: [0.5, 0.18, 0.06], mat: 1) }
        try add(gantry, [Mat.pbr(rgb(0x2A2D35), rough: 0.4, metal: 0.8), Mat.pbr(.red, rough: 0.2, emissive: rgb(0xFF2A2A), emissiveIntensity: 4)], "gantry")
        var bannerB = MeshBatch()
        bannerB.box(gm * translation([0, 8.3, 0]), size: [20, 1.0, 1.2], mat: 0)
        let bannerTex = tex(Tex.banner("APEX DRIFT", bg: 0xFF3B6B, fg: 0xFFFFFF))
        try add(bannerB, [Mat.pbr(.white, rough: 0.4, tex: bannerTex, emissive: night ? .white : nil, emissiveIntensity: 1.5)], "banner")

        var stand = MeshBatch()
        var rng = RNG(77)
        let sm = track.matrix(at: 60, d: -17)
        for k in 0..<7 {
            let x = -Float(k) * 1.5, yy = 0.4 + Float(k) * 0.7
            stand.box(sm * translation([x, yy / 2, 0]), size: [1.5, yy, 80], mat: 0)
            stand.box(sm * translation([x + 0.3, yy + 0.22, 0]), size: [0.5, 0.45, 80], mat: 1)
            var z: Float = -39
            while z < 39 {
                if rng.next() < 0.75 {
                    stand.box(sm * translation([x - 0.15, yy + 0.35, z]), size: [0.4, 0.7, 0.4], mat: UInt32(2 + Int(rng.next() * 4)))
                }
                z += 0.75
            }
        }
        stand.box(sm * translation([-5, 7.2, 0]), size: [12, 0.3, 82], mat: 0)
        stand.box(sm * translation([-11, 3.6, 0]), size: [0.4, 7.2, 82], mat: 0)
        let crowd: [RealityKit.Material] = ([0xE8E8E8, 0xD84040, 0x3060C0, 0xF2C230] as [UInt32]).map { Mat.pbr(rgb($0), rough: 0.8) }
        try add(stand, [Mat.pbr(rgb(0x8A8F98), rough: 0.7), Mat.pbr(rgb(0x2F5FB0), rough: 0.5)] + crowd, "stand")

        // MARK: chevron boards on the outside of corners
        var chev = MeshBatch()
        var i = 0
        while i < n {
            if cu[i] >= 3.2 && abs(track.kappa[i]) * RaceSim.ku >= 2.5 {
                let k = track.kappa[i]
                let d: Float = k > 0 ? -(wo + 0.6) : (wo + 0.6)
                let m = track.matrix(at: Float(i) * ds, d: d)
                chev.box(m * translation([0, 1.55, 0]), size: [2.6, 1.1, 0.08], mat: k > 0 ? 0 : 1)
                chev.box(m * translation([0, 0.5, 0.1]), size: [0.12, 1.4, 0.12], mat: 2)
                i += 14
            } else { i += 2 }
        }
        try add(chev, [Mat.pbr(.white, rough: 0.5, tex: tex(Tex.chevron(right: true)), emissive: night ? .white : nil, emissiveIntensity: 0.8),
                       Mat.pbr(.white, rough: 0.5, tex: tex(Tex.chevron(right: false)), emissive: night ? .white : nil, emissiveIntensity: 0.8),
                       Mat.pbr(rgb(0x666A70), rough: 0.5, metal: 0.8)], "chevrons")

        // MARK: scenery
        var r = RNG(UInt64(theme.rawValue) * 31 + 5)
        func spot(_ i: Int, _ dMin: Float, _ dMax: Float) -> simd_float4x4? {
            let side: Float = r.next() < 0.5 ? -1 : 1
            let width = innerLimit(i, side: side)
            let d = r.range(dMin, dMax)
            guard d < width - 3 else { return nil }
            var m = track.matrix(at: Float(i) * ds, d: d * side)
            m.columns.3.y = groundY(i, d * side, width: width) - 0.1
            return m * rotation(r.range(0, 6.28), [0, 1, 0])
        }

        switch theme {
        case .coast:
            var palms = MeshBatch()
            var k = 0
            while k < n {
                if r.next() < 0.6, let m = spot(k, 13, 34) { addPalm(&palms, m, height: r.range(7, 12), rng: &r) }
                if r.next() < 0.35, let m = spot(k, 12, 36) {
                    let s = r.range(1.0, 2.2)
                    palms.sphere(m * translation([0, s * 0.5, 0]) * scaling([s * 1.3, s * 0.8, s]), radius: 1, mat: 2)
                }
                k += 7
            }
            // lighthouse landmark and a few sailing boats
            let lm = track.matrix(at: track.length * 0.42, d: -60)
            palms.cylinder(lm * translation([0, 14, 0]), radius: 3.2, radiusTop: 2.2, height: 28, segments: 20, mat: 3)
            for b in 0..<4 { palms.cylinder(lm * translation([0, 4 + Float(b) * 7, 0]), radius: 3.25 - Float(b) * 0.28, radiusTop: 3.05 - Float(b) * 0.28, height: 2.4, segments: 20, mat: 4) }
            palms.cylinder(lm * translation([0, 29.5, 0]), radius: 1.8, height: 3, segments: 16, mat: 5)
            for _ in 0..<10 {
                let s = r.range(0, track.length)
                let d: Float = (r.next() < 0.5 ? -1 : 1) * r.range(140, 420)
                var m = track.matrix(at: s, d: d) * rotation(r.range(0, 6.28), [0, 1, 0])
                m.columns.3.y = baseY - 0.2
                palms.box(m * translation([0, 0.5, 0]), size: [2.4, 1.0, 8], mat: 3)
                palms.cylinder(m * translation([0, 6, 0.5]), radius: 0.08, height: 10, segments: 6, mat: 6)
                palms.quad(xform(m, [0, 1.6, 0.6]), xform(m, [0, 1.6, -2.5]), xform(m, [0, 10.5, 0.6]), xform(m, [0, 10.5, 0.6]), mat: 3)
                palms.quad(xform(m, [0, 1.6, -2.5]), xform(m, [0, 1.6, 0.6]), xform(m, [0, 10.5, 0.6]), xform(m, [0, 10.5, 0.6]), mat: 3)
            }
            try add(palms, [Mat.pbr(.white, rough: 0.9, tex: tex(Tex.bark())), Mat.pbr(rgb(0x2E8B3A), rough: 0.7),
                            Mat.pbr(rgb(0x3D8F45), rough: 0.85), Mat.pbr(rgb(0xF4F4F4), rough: 0.5),
                            Mat.pbr(rgb(0xD8302A), rough: 0.5), Mat.pbr(rgb(0xFFF2B0), rough: 0.2, emissive: rgb(0xFFF2B0), emissiveIntensity: 2),
                            Mat.pbr(rgb(0x888888), rough: 0.4, metal: 1)], "coast-props")

        case .canyon:
            var rocks = MeshBatch()
            var k = 0
            while k < n {
                if r.next() < 0.55, let m = spot(k, 12, 36) {
                    let s = r.range(1.5, 6)
                    rocks.sphere(m * translation([0, s * 0.3, 0]) * scaling([s * r.range(0.8, 1.6), s * r.range(0.5, 1.1), s]), radius: 1, segments: 8, rings: 5, mat: 0)
                }
                if r.next() < 0.3, let m = spot(k, 12, 34) {
                    let h = r.range(3, 6)
                    rocks.cylinder(m * translation([0, h / 2, 0]), radius: 0.32, height: h, segments: 10, mat: 1)
                    rocks.cylinder(m * translation([0.7, h * 0.55, 0]), radius: 0.22, height: h * 0.45, segments: 8, mat: 1)
                    rocks.box(m * translation([0.38, h * 0.38, 0]), size: [0.6, 0.32, 0.32], mat: 1)
                }
                k += 7
            }
            for _ in 0..<36 {
                let s = r.range(0, track.length)
                let d: Float = (r.next() < 0.5 ? -1 : 1) * r.range(120, 520)
                var m = track.matrix(at: s, d: d) * rotation(r.range(0, 6.28), [0, 1, 0])
                m.columns.3.y = baseY
                let h = r.range(35, 140), w = r.range(60, 200)
                rocks.box(m * translation([0, h / 2, 0]), size: [w, h, w * r.range(0.4, 0.9)], mat: 2, uvScale: 30)
                rocks.box(m * translation([0, h + h * 0.08, 0]), size: [w * 0.8, h * 0.16, w * 0.5], mat: 2, uvScale: 30)
            }
            try add(rocks, [Mat.pbr(.white, rough: 0.9, tex: tex(Tex.rock())), Mat.pbr(rgb(0x3F7A44), rough: 0.7),
                            Mat.pbr(.white, rough: 0.95, tex: tex(Tex.rock()))], "canyon-props")

        case .harbor:
            var city = MeshBatch()
            var lamps = MeshBatch()
            var k = 0
            while k < n {
                if r.next() < 0.7, let m = spot(k, 16, 36) {
                    let h = r.range(14, 70), w = r.range(9, 20), dpt = r.range(9, 18)
                    city.box(m * translation([0, h / 2, 0]), size: [w, h, dpt], mat: UInt32(Int(r.next() * 3)), uvScale: 8)
                    city.box(m * translation([0, h + 0.4, 0]), size: [w * 0.9, 0.8, dpt * 0.9], mat: 3)
                    if r.next() < 0.5 { lamps.cylinder(m * translation([0, h + 3, 0]), radius: 0.15, height: 5, segments: 6, mat: 0) ; lamps.box(m * translation([0, h + 5.6, 0]), size: [0.4, 0.4, 0.4], mat: 2) }
                }
                if k % 20 == 0 {
                    for side: Float in [-1, 1] {
                        let m = track.matrix(at: Float(k) * ds, d: (wo + 0.5) * side)
                        lamps.cylinder(m * translation([0, 4.5, 0]), radius: 0.12, height: 9, segments: 8, mat: 0)
                        lamps.box(m * translation([-side * 1.2, 9, 0]), size: [2.4, 0.14, 0.14], mat: 0)
                        lamps.box(m * translation([-side * 2.3, 8.85, 0]), size: [0.9, 0.18, 0.4], mat: 1)
                    }
                }
                k += 6
            }
            for _ in 0..<70 {
                let s = r.range(0, track.length)
                let d: Float = (r.next() < 0.5 ? -1 : 1) * r.range(60, 160)
                var m = track.matrix(at: s, d: d) * rotation(r.range(0, 6.28), [0, 1, 0])
                m.columns.3.y = baseY - 0.3
                let stack = 1 + Int(r.next() * 3)
                for q in 0..<stack { city.box(m * translation([0, 1.3 + Float(q) * 2.6, 0]), size: [2.5, 2.6, 12], mat: UInt32(4 + Int(r.next() * 3))) }
            }
            try add(city, [Mat.pbr(.white, rough: 0.4, tex: tex(Tex.windows(night: true, seed: 1)), emissive: .white, emissiveIntensity: 1.6),
                           Mat.pbr(.white, rough: 0.4, tex: tex(Tex.windows(night: true, seed: 2)), emissive: .white, emissiveIntensity: 1.6),
                           Mat.pbr(.white, rough: 0.4, tex: tex(Tex.windows(night: true, seed: 3)), emissive: .white, emissiveIntensity: 1.6),
                           Mat.pbr(rgb(0x0E1020), rough: 0.6),
                           Mat.pbr(rgb(0xB8322A), rough: 0.6, metal: 0.4), Mat.pbr(rgb(0x2A5FA8), rough: 0.6, metal: 0.4), Mat.pbr(rgb(0xD89A2A), rough: 0.6, metal: 0.4)],
                    "city")
            try add(lamps, [Mat.pbr(rgb(0x3A3F4E), rough: 0.4, metal: 0.9),
                            Mat.pbr(rgb(0xFFF1C8), rough: 0.2, emissive: rgb(0xFFE6B0), emissiveIntensity: 8),
                            Mat.pbr(rgb(0xFF2020), rough: 0.2, emissive: rgb(0xFF2020), emissiveIntensity: 6)], "lamps")
        }
        return root
    }

    /// Curved, segmented trunk with drooping fronds.
    static func addPalm(_ b: inout MeshBatch, _ m: simd_float4x4, height: Float, rng: inout RNG) {
        let segs = 7
        let lean = rng.range(0.4, 1.6)
        var top = SIMD3<Float>.zero
        for s in 0..<segs {
            let t0 = Float(s) / Float(segs), t1 = Float(s + 1) / Float(segs)
            let p0 = SIMD3<Float>(lean * t0 * t0, height * t0, 0), p1 = SIMD3<Float>(lean * t1 * t1, height * t1, 0)
            let mid = (p0 + p1) / 2
            let dir = simd_normalize(p1 - p0)
            let rot = simd_float4x4(simd_quatf(from: [0, 1, 0], to: dir))
            b.cylinder(m * translation(mid) * rot, radius: 0.24 - 0.1 * t0, radiusTop: 0.22 - 0.1 * t1, height: simd_length(p1 - p0) + 0.05, segments: 8, mat: 0, caps: false)
            top = p1
        }
        for f in 0..<9 {
            let a = Float(f) / 9 * 2 * .pi + rng.range(-0.2, 0.2)
            let droop = rng.range(0.35, 0.75)
            let len = rng.range(3.2, 4.4)
            let frond = translation(top) * rotation(a, [0, 1, 0]) * rotation(-droop, [0, 0, 1]) * translation([len / 2, 0, 0])
            b.box(m * frond * scaling([1, 1, 1]), size: [len, 0.06, 0.9], mat: 1)
            b.box(m * frond * translation([len * 0.25, -0.25, 0]) * rotation(-0.4, [0, 0, 1]), size: [len * 0.5, 0.05, 0.7], mat: 1)
        }
        b.sphere(m * translation(top + [0.1, -0.3, 0]), radius: 0.35, segments: 6, rings: 4, mat: 0)
    }
}
