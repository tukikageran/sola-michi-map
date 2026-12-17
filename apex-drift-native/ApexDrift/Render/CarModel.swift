import Foundation
import RealityKit
import simd

/// Generic, original sports-coupe shape lofted from cross sections. Model space: front = +z, up = +y,
/// length 4.5 m, width ~1.96 m. Meshes are shared by all eight cars; only the paint differs.
@MainActor final class CarMeshes {
    let body: MeshResource          // materials: 0 paint, 1 glass
    let trim: MeshResource          // 0 black plastic, 1 chrome, 2 carbon
    let wheel: MeshResource         // 0 tyre, 1 rim, 2 brake disc
    let tail: MeshResource          // 0 lamp
    let head: MeshResource          // 0 lamp
    let glass: PhysicallyBasedMaterial
    let trimMats: [PhysicallyBasedMaterial]
    let wheelMats: [PhysicallyBasedMaterial]
    let headMat: PhysicallyBasedMaterial

    static let wheelRadius: Float = 0.35
    static let wheelPos: [SIMD3<Float>] = [[0.84, 0.35, 1.38], [-0.84, 0.35, 1.38], [0.84, 0.35, -1.36], [-0.84, 0.35, -1.36]]

    init() throws {
        body = try CarMeshes.loftBody().resource(name: "body")

        var t = MeshBatch()
        // rear diffuser, front splitter, side skirts, grille, mirrors' stalks
        t.box(translation([0, 0.24, -2.16]), size: [1.7, 0.16, 0.22], mat: 0)
        t.box(translation([0, 0.2, 2.18]), size: [1.8, 0.05, 0.3], mat: 2)
        t.box(translation([0, 0.4, 2.2]), size: [1.1, 0.16, 0.1], mat: 0)
        for x: Float in [-0.99, 0.99] {
            t.box(translation([x, 0.24, 0]), size: [0.06, 0.1, 2.1], mat: 2)
            t.box(translation([x * 1.02, 1.0, 0.62]), size: [0.16, 0.1, 0.2], mat: 0)
        }
        // rear wing on two struts
        t.box(translation([0, 1.12, -1.98]), size: [1.78, 0.04, 0.32], mat: 2)
        for x: Float in [-0.62, 0.62] {
            t.box(translation([x, 0.98, -1.98]), size: [0.05, 0.26, 0.12], mat: 0)
            t.box(translation([x * 1.43, 1.08, -1.98]), size: [0.03, 0.14, 0.36], mat: 2)
        }
        // exhausts
        for x: Float in [-0.32, 0.32] {
            t.cylinder(translation([x, 0.3, -2.22]) * rotation(.pi / 2, [1, 0, 0]), radius: 0.055, height: 0.16, segments: 12, mat: 1)
        }
        // licence plate
        t.box(translation([0, 0.55, -2.215]), size: [0.5, 0.12, 0.02], mat: 1)
        trim = try t.resource(name: "trim")

        var w = MeshBatch()
        let axle = rotation(.pi / 2, [0, 0, 1])
        w.cylinder(axle, radius: CarMeshes.wheelRadius, height: 0.27, segments: 22, mat: 0)
        w.cylinder(translation([0.01, 0, 0]) * axle, radius: 0.24, height: 0.275, segments: 20, mat: 1, caps: true)
        w.cylinder(translation([-0.02, 0, 0]) * axle, radius: 0.19, height: 0.2, segments: 16, mat: 2)
        for k in 0..<5 {
            let a = Float(k) / 5 * 2 * .pi
            w.box(rotation(a, [1, 0, 0]) * translation([0.012, 0.12, 0]), size: [0.29, 0.2, 0.05], mat: 1)
        }
        wheel = try w.resource(name: "wheel")

        var tl = MeshBatch()
        for x: Float in [-0.6, 0.6] {
            tl.box(translation([x, 0.74, -2.17]), size: [0.5, 0.07, 0.06], mat: 0)
            tl.box(translation([x * 0.62, 0.72, -2.19]), size: [0.18, 0.05, 0.04], mat: 0)
        }
        tl.box(translation([0, 0.78, -2.12]), size: [0.7, 0.025, 0.05], mat: 0)
        tail = try tl.resource(name: "tail")

        var hl = MeshBatch()
        for x: Float in [-0.64, 0.64] { hl.box(translation([x, 0.6, 2.08]) * rotation(x > 0 ? -0.35 : 0.35, [0, 1, 0]), size: [0.42, 0.07, 0.2], mat: 0) }
        head = try hl.resource(name: "head")

        glass = Mat.pbr(rgb(0x0B0F16), rough: 0.04, metal: 0.1, clearcoat: 1)
        trimMats = [Mat.pbr(rgb(0x121316), rough: 0.6), Mat.pbr(rgb(0xD8DCE2), rough: 0.12, metal: 1), Mat.pbr(rgb(0x1A1B1F), rough: 0.3, metal: 0.4, clearcoat: 1)]
        wheelMats = [Mat.pbr(rgb(0x151515), rough: 0.92), Mat.pbr(rgb(0xBFC4CC), rough: 0.18, metal: 1), Mat.pbr(rgb(0x55585E), rough: 0.5, metal: 0.8)]
        headMat = Mat.pbr(rgb(0xE8F2FF), rough: 0.1, emissive: rgb(0xEAF4FF), emissiveIntensity: 2)
    }

    /// Lofted body: stations along z, each a right-half profile mirrored to a closed ring.
    private static func loftBody() -> MeshBatch {
        // z, bottom, beltline, roof, half width, roof half width
        let st: [[Float]] = [
            [-2.25, 0.30, 0.62, 0.62, 0.74, 0.60],
            [-2.15, 0.20, 0.78, 0.78, 0.92, 0.74],
            [-1.90, 0.18, 0.86, 0.86, 0.96, 0.78],
            [-1.50, 0.17, 0.90, 0.90, 0.98, 0.70],
            [-1.20, 0.17, 0.92, 0.98, 0.99, 0.62],
            [-0.90, 0.17, 0.93, 1.12, 0.99, 0.66],
            [-0.50, 0.17, 0.93, 1.24, 0.99, 0.68],
            [ 0.00, 0.17, 0.92, 1.26, 0.99, 0.69],
            [ 0.25, 0.17, 0.91, 1.24, 0.99, 0.69],
            [ 0.55, 0.17, 0.88, 1.08, 0.99, 0.70],
            [ 0.90, 0.17, 0.85, 0.85, 0.99, 0.74],
            [ 1.30, 0.18, 0.80, 0.80, 0.97, 0.74],
            [ 1.80, 0.20, 0.72, 0.72, 0.93, 0.70],
            [ 2.10, 0.23, 0.62, 0.62, 0.86, 0.64],
            [ 2.25, 0.30, 0.52, 0.52, 0.72, 0.56],
        ]
        func sample(_ u: Float) -> [Float] {
            let f = u * Float(st.count - 1)
            let i = min(st.count - 2, Int(f)), t = f - Float(i)
            let p0 = st[max(0, i - 1)], p1 = st[i], p2 = st[i + 1], p3 = st[min(st.count - 1, i + 2)]
            return (0..<6).map { k in
                let a = p1[k], b = p2[k], m1 = (p2[k] - p0[k]) / 2, m2 = (p3[k] - p1[k]) / 2
                let t2 = t * t, t3 = t2 * t
                return (2 * t3 - 3 * t2 + 1) * a + (t3 - 2 * t2 + t) * m1 + (-2 * t3 + 3 * t2) * b + (t3 - t2) * m2
            }
        }
        let stations = 44
        var rings: [[SIMD2<Float>]] = []
        var zs: [Float] = []
        var cabin: [Float] = []
        var slope: [Float] = []
        var prevRoof: Float = 0
        for i in 0..<stations {
            let s = sample(Float(i) / Float(stations - 1))
            let (z, yb, yl, yr, w, wr) = (s[0], s[1], s[2], s[3], s[4], s[5])
            let c = clampf((yr - yl) / 0.25, 0, 1)
            func mixp(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float> { a + (b - a) * c }
            let half: [SIMD2<Float>] = [
                [0, yb], [w * 0.86, yb], [w, yb + 0.14], [w, yl - 0.12], [w * 0.965, yl],
                mixp([w * 0.86, yl + 0.02], [wr, yl + (yr - yl) * 0.45]),
                mixp([w * 0.62, yl + 0.035], [wr * 0.9, yr - 0.03]),
                mixp([w * 0.32, yl + 0.045], [wr * 0.55, yr]),
                mixp([0, yl + 0.05], [0, yr + 0.01]),
            ]
            // subdivide each segment once (Catmull-Rom midpoint) for a smoother silhouette
            var fine: [SIMD2<Float>] = []
            for j in 0..<(half.count - 1) {
                let a = half[max(0, j - 1)], b = half[j], cc = half[j + 1], d = half[min(half.count - 1, j + 2)]
                fine.append(b)
                fine.append((b + cc) * 0.5625 - (a + d) * 0.0625)
            }
            fine.append(half[half.count - 1])
            var ring = fine
            for j in stride(from: fine.count - 2, through: 1, by: -1) { ring.append(SIMD2(-fine[j].x, fine[j].y)) }
            rings.append(ring)
            zs.append(z)
            cabin.append(c)
            slope.append(i == 0 ? 0 : abs(yr - prevRoof) / max(0.001, z - zs[max(0, i - 1)]))
            prevRoof = yr
        }

        var b = MeshBatch()
        let rn = rings[0].count
        let topIndex = (rn) / 2  // ring index of the roof center line (16)
        var grid: [[UInt32]] = []
        for i in 0..<stations {
            grid.append(rings[i].map { b.vertex(SIMD3($0.x, $0.y, zs[i]), .zero) })
        }
        // which of the 8 profile segments the quad starting at ring index j belongs to
        func segIndex(_ j: Int) -> Int { j < topIndex ? j / 2 : (rn - j - 1) / 2 }
        for i in 0..<(stations - 1) {
            for j in 0..<rn {
                let j2 = (j + 1) % rn
                let seg = segIndex(j)
                let isCabin = cabin[i] > 0.6 && cabin[i + 1] > 0.6
                let sideGlass = isCabin && (seg == 4 || seg == 5) && i > 0
                let roofSlope = max(slope[i], slope[i + 1])
                let screen = cabin[i] > 0.15 && (seg == 6 || seg == 7) && roofSlope > 0.32
                let mat: UInt32 = (sideGlass || screen) ? 1 : 0
                let a = grid[i][j], bb = grid[i + 1][j], c = grid[i + 1][j2], d = grid[i][j2]
                b.tri(a, c, bb, mat)
                b.tri(a, d, c, mat)
            }
        }
        // caps
        for (i, front) in [(0, false), (stations - 1, true)] {
            var ctr = SIMD3<Float>.zero
            for v in grid[i] { ctr += b.positions[Int(v)] }
            ctr /= Float(rn)
            let c = b.vertex(ctr, .zero)
            for j in 0..<rn {
                let j2 = (j + 1) % rn
                if front { b.tri(c, grid[i][j], grid[i][j2], 0) } else { b.tri(c, grid[i][j2], grid[i][j], 0) }
            }
        }
        b.smoothNormals()
        return b
    }
}

/// One car in the scene: body, trim, lamps, four wheels that steer and spin, plus a drift-smoke emitter.
@MainActor final class CarRig {
    let root = Entity()
    let model = Entity()
    let body: ModelEntity
    let tail: ModelEntity
    private(set) var steerPivots: [Entity] = []
    private(set) var spinners: [Entity] = []
    private var spin: Float = 0
    private var tailOn = MaterialState.unknown
    private let tailDim: PhysicallyBasedMaterial
    private let tailBright: PhysicallyBasedMaterial
    let smoke = Entity()
    private var smoking = false

    enum MaterialState { case unknown, on, off }

    init(meshes: CarMeshes, paint: PColor, night: Bool) {
        body = ModelEntity(mesh: meshes.body, materials: [Mat.paint(paint), meshes.glass])
        tailDim = Mat.pbr(rgb(0x5A0B10), rough: 0.2, emissive: rgb(0xFF1A2A), emissiveIntensity: night ? 1.6 : 0.6)
        tailBright = Mat.pbr(rgb(0x7A0B10), rough: 0.2, emissive: rgb(0xFF2030), emissiveIntensity: 6)
        tail = ModelEntity(mesh: meshes.tail, materials: [tailDim])
        // model faces +z; the rig faces -z (RealityKit forward), so turn the model around.
        model.orientation = simd_quatf(angle: .pi, axis: [0, 1, 0])
        root.addChild(model)
        model.addChild(body)
        model.addChild(ModelEntity(mesh: meshes.trim, materials: meshes.trimMats))
        model.addChild(tail)
        model.addChild(ModelEntity(mesh: meshes.head, materials: [meshes.headMat]))
        for p in CarMeshes.wheelPos {
            let pivot = Entity()
            pivot.position = p
            let spinner = Entity()
            let w = ModelEntity(mesh: meshes.wheel, materials: meshes.wheelMats)
            if p.x < 0 { w.orientation = simd_quatf(angle: .pi, axis: [0, 1, 0]) }   // rim face outwards
            spinner.addChild(w)
            pivot.addChild(spinner)
            model.addChild(pivot)
            steerPivots.append(pivot)
            spinners.append(spinner)
        }
        // soft contact shadow under the car
        var shadow = MeshBatch()
        shadow.quad([-1.1, 0.02, -2.4], [-1.1, 0.02, 2.4], [1.1, 0.02, 2.4], [1.1, 0.02, -2.4], mat: 0)
        if let m = try? shadow.resource(name: "shadow") {
            var u = UnlitMaterial(color: .black)
            u.blending = .transparent(opacity: .init(floatLiteral: 0.35))
            model.addChild(ModelEntity(mesh: m, materials: [u]))
        }
        smoke.position = [0, 0.25, -1.5]
        smoke.components.set(CarRig.smokeEmitter(night: night))
        model.addChild(smoke)
    }

    static func smokeEmitter(night: Bool) -> ParticleEmitterComponent {
        var e = ParticleEmitterComponent()
        e.emitterShape = .box
        e.emitterShapeSize = [1.9, 0.1, 0.4]
        e.particlesInheritTransform = false
        e.isEmitting = false
        e.speed = 0.6
        e.mainEmitter.birthRate = 260
        e.mainEmitter.lifeSpan = 1.1
        e.mainEmitter.size = 0.35
        e.mainEmitter.sizeMultiplierAtEndOfLifespan = 7
        e.mainEmitter.color = .constant(.single(night ? rgb(0xA9A6C8, 0.35) : rgb(0xF2F2F2, 0.45)))
        e.mainEmitter.opacityCurve = .linearFadeOut
        e.mainEmitter.blendMode = .alpha
        return e
    }

    func update(racer: Racer, frame fr: TrackData.Frame, dt: Float) {
        let up = SIMD3<Float>(0, 1, 0)
        let z = -fr.f
        let y = simd_normalize(simd_cross(z, fr.r))
        let base = simd_quatf(simd_float3x3(columns: (fr.r, y, z)))
        let lean = racer.slip * 0.06 + racer.steerVis * 0.015
        root.orientation = base * simd_quatf(angle: -racer.slip, axis: up) * simd_quatf(angle: lean, axis: [0, 0, 1])
        root.position = fr.p + fr.r * racer.d

        spin += racer.v * dt / CarMeshes.wheelRadius
        let spinQ = simd_quatf(angle: spin, axis: [1, 0, 0])
        let steer = clampf(racer.steerVis * 0.32 - racer.slip * 0.9, -0.6, 0.6)
        for i in 0..<4 {
            spinners[i].orientation = spinQ
            if i < 2 { steerPivots[i].orientation = simd_quatf(angle: steer, axis: up) }
        }
        let want: MaterialState = racer.braking ? .on : .off
        if want != tailOn {
            tail.model?.materials = [want == .on ? tailBright : tailDim]
            tailOn = want
        }
        let smokeNow = (racer.drifting || racer.wall != 0) && racer.v > 20
        if smokeNow != smoking, var e = smoke.components[ParticleEmitterComponent.self] {
            e.isEmitting = smokeNow
            smoke.components.set(e)
            smoking = smokeNow
        }
    }
}
