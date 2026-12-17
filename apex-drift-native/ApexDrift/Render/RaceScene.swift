import Foundation
import RealityKit
import simd

/// Owns every entity in the 3D view and mirrors the simulation into it each frame.
@MainActor final class RaceScene {
    let root = Entity()
    private let world = Entity()
    let camera = PerspectiveCamera()
    private let sun = DirectionalLight()
    private let ibl = Entity()
    private var sky: ModelEntity?
    private var headlight: SpotLight?
    private(set) var cars: [CarRig] = []
    private var carMeshes: CarMeshes?
    private var camPos = SIMD3<Float>.zero
    private var camInit = false
    private var shake: Float = 0
    private(set) var loadedStage = -1
    private var sunDir = SIMD3<Float>(0.3, 0.8, 0.2)

    static let paints: [UInt32] = [0xD0142C, 0xF2C230, 0x23252C, 0x1F7FE0, 0x8C9098, 0xFF6A1F, 0x8B3BD8, 0x22B88A]

    init() {
        root.addChild(world)
        root.addChild(ibl)
        camera.camera.fieldOfViewInDegrees = 60
        camera.camera.near = 0.1
        camera.camera.far = 9000
        root.addChild(camera)
        sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: 70, depthBias: 1.5)
        root.addChild(sun)
    }

    /// Rebuilds the circuit, sky, lighting and the eight cars for a stage.
    func load(stage: Int, track: TrackData) throws {
        let theme = STAGES[stage].theme
        let night = theme == .harbor
        world.children.removeAll()
        cars.removeAll()
        headlight = nil

        if carMeshes == nil { carMeshes = try CarMeshes() }
        world.addChild(try TrackBuilder.build(track: track, theme: theme))

        // sky dome (unlit, follows the camera) + the same image as image-based lighting
        let skyImg = Tex.sky(theme)
        var dome = MeshBatch()
        dome.sphere(matrix_identity_float4x4, radius: 4000, segments: 48, rings: 24, mat: 0)
        if let tex = Mat.texture(skyImg) {
            var m = UnlitMaterial()
            m.color = .init(tint: .white, texture: .init(tex))
            m.faceCulling = .none
            let e = ModelEntity(mesh: try dome.resource(name: "sky"), materials: [m])
            world.addChild(e)
            sky = e
        }
        if let env = try? EnvironmentResource.generate(fromEquirectangular: skyImg) {
            ibl.components.set(ImageBasedLightComponent(source: .single(env), intensityExponent: night ? 0.4 : 1.2))
        }

        sunDir = Tex.sunDirection(theme)
        switch theme {
        case .coast: sun.light.intensity = 9000; sun.light.color = rgb(0xFFF6E8)
        case .canyon: sun.light.intensity = 6500; sun.light.color = rgb(0xFFB070)
        case .harbor: sun.light.intensity = 900; sun.light.color = rgb(0x8EA0FF)
        }

        guard let meshes = carMeshes else { return }
        for i in 0..<8 {
            let rig = CarRig(meshes: meshes, paint: rgb(RaceScene.paints[i]), night: night)
            world.addChild(rig.root)
            cars.append(rig)
        }
        if night, let player = cars.first {
            let spot = SpotLight()
            spot.light.intensity = 90000
            spot.light.innerAngleInDegrees = 25
            spot.light.outerAngleInDegrees = 50
            spot.light.attenuationRadius = 90
            spot.light.color = rgb(0xEAF2FF)
            spot.position = [0, 0.8, -2.0]
            spot.orientation = simd_quatf(angle: -0.12, axis: [1, 0, 0])   // rig forward is -z, a spot shines along -z
            player.root.addChild(spot)
            headlight = spot
        }
        applyIBL(world)
        loadedStage = stage
        camInit = false
    }

    private func applyIBL(_ e: Entity) {
        if e is ModelEntity { e.components.set(ImageBasedLightReceiverComponent(imageBasedLight: ibl)) }
        for c in e.children { applyIBL(c) }
    }

    func bump() { shake = 0.6 }

    func sync(sim: RaceSim, dt: Float) {
        let track = sim.track
        let racers = sim.all
        for (i, rc) in racers.enumerated() where i < cars.count {
            cars[i].update(racer: rc, frame: track.frame(at: rc.s), dt: dt)
        }

        // chase camera aligned with the track (so a drifting car visibly slides across the view)
        let p = sim.player
        let f0 = track.frame(at: p.s)
        let carPos = f0.p + f0.r * p.d
        let back = track.frame(at: p.s - 7.2)
        var desired = back.p + back.r * (p.d * 0.82) + SIMD3<Float>(0, 2.6, 0)
        desired.y = max(desired.y, carPos.y + 1.6)
        if !camInit { camPos = desired; camInit = true }
        camPos += (desired - camPos) * min(1, dt * 9)
        if p.wall != 0 && p.v > 15 { shake = min(1, shake + dt * 3) }
        shake = max(0, shake - dt * 2.5)
        let jitter = SIMD3<Float>(Float.random(in: -1...1), Float.random(in: -1...1), 0) * shake * 0.08
        let target = carPos + f0.f * 6 + SIMD3<Float>(0, 1.0, 0)
        camera.look(at: target, from: camPos + jitter, relativeTo: nil)
        camera.orientation = camera.orientation * simd_quatf(angle: -p.slip * 0.07, axis: [0, 0, 1])
        let speedK = min(p.v / RaceSim.vmax, 1.2)
        let fov = 58 + 12 * speedK + (p.boost > 0 ? 6 : 0)
        camera.camera.fieldOfViewInDegrees += (fov - camera.camera.fieldOfViewInDegrees) * min(1, dt * 4)

        sky?.position = camPos
        sun.look(at: carPos, from: carPos + sunDir * 80, relativeTo: nil)
    }
}
