import Foundation

struct Controls {
    var steer: Float = 0      // -1 left … +1 right
    var accel = false
    var brake = false
    var drift = false
}

enum SimEvent {
    case count(Int), go, lap(Int), finalLap, boost, bump, finish(Int)
}

struct Racer {
    var name: String
    var paint: Int
    var s: Float           // position along the loop (m)
    var d: Float           // lateral offset from center line (m), + = right
    var dist: Float        // total race distance (m); crosses 0 at the start line
    var v: Float = 0       // m/s
    var skill: Float = 1
    var lane: Float = 0
    var drifting = false
    var driftDir: Float = 0
    var charge: Float = 0
    var boost: Float = 0
    var slip: Float = 0    // visual yaw against the track (rad), + = nose to the right
    var steerVis: Float = 0
    var wall: Float = 0
    var braking = false
    var finished = false
    var finishTime: Float = 0
}

enum Phase { case attract, countdown, racing, finished }

/// Arcade race simulation in track coordinates. Walls at both sides: the car can never leave the course.
/// Constants were tuned against a prototype bot (see README): drifting is what makes over-speed corners holdable.
final class RaceSim {
    static let vmax: Float = 83.3          // 300 km/h
    static let acc: Float = vmax / 5.5
    static let brk: Float = -vmax * 1.1
    static let dec: Float = -vmax / 7
    static let hw: Float = 7               // road half width (m)
    static let lim: Float = 8.3            // car center limit before touching the wall
    static let cf: Float = 0.36            // outward push per (v² · κ)
    static let ku: Float = 480             // κ → "corner units" (6 ≈ 80 m radius)
    static let laps = 3
    static let rivalNames = ["VOLT", "RAVEN", "KITE", "ONYX", "BLAZE", "NOVA", "ZEPH"]

    let track: TrackData
    let stage: Int
    private(set) var phase: Phase
    private(set) var player: Racer
    private(set) var rivals: [Racer]
    private(set) var countdown: Float = 3.6
    private(set) var raceTime: Float = 0
    private(set) var lapTimes: [Float] = []
    private(set) var lap = 0
    private(set) var rank = 8
    private(set) var finishRank = 0
    var autopilot = false
    var events: [SimEvent] = []

    private var lapStart: Float = 0
    private var brakeHeld: Float = 0
    private var tapTimer: Float = 0
    private var release: Float = 0
    private var tapDrift = false
    private var lastCount = 4
    private var bumpCool: Float = 0

    init(track: TrackData, stage: Int, attract: Bool) {
        self.track = track
        self.stage = stage
        phase = attract ? .attract : .countdown
        let L = track.length
        func grid(_ i: Int) -> Float { L - 8 - Float(i) * 12 }
        player = Racer(name: "YOU", paint: 0, s: grid(7), d: 3.5, dist: grid(7) - L)
        let skills = STAGES[stage].skills
        rivals = (0..<7).map { i in
            let lane: Float = i % 2 == 1 ? 3.5 : -3.5
            return Racer(name: RaceSim.rivalNames[i], paint: i + 1, s: grid(i), d: lane, dist: grid(i) - L,
                         skill: skills[i], lane: lane)
        }
    }

    var all: [Racer] { [player] + rivals }
    var raceLength: Float { Float(RaceSim.laps) * track.length }

    func update(_ dt: Float, input: Controls) {
        bumpCool -= dt
        if phase == .countdown {
            countdown -= dt
            let n = Int(ceil(countdown))
            if n != lastCount && n >= 1 && n <= 3 { events.append(.count(n)) }
            lastCount = n
            if countdown <= 0 { phase = .racing; events.append(.go) }
            return
        }
        if phase == .racing || phase == .finished { raceTime += dt }
        let c = (autopilot || phase == .attract || phase == .finished) ? bot() : input
        stepPlayer(dt, c)
        for i in rivals.indices { stepAI(i, dt) }
        rank = rivals.filter { $0.dist > player.dist }.count + 1
        for i in rivals.indices where !rivals[i].finished && rivals[i].dist >= raceLength {
            rivals[i].finished = true
            rivals[i].finishTime = raceTime
        }
        if phase == .racing && player.dist >= raceLength {
            phase = .finished
            player.finished = true
            player.finishTime = raceTime
            finishRank = rank
            var p = player
            finishDrift(&p, announce: false)
            player = p
            events.append(.finish(rank))
        }
    }

    private func finishDrift(_ p: inout Racer, announce: Bool = true) {
        guard p.drifting else { return }
        if p.charge > 0.5 {
            p.boost = min(0.6 + p.charge * 0.55, 2.2)
            if announce && phase == .racing { events.append(.boost) }
        }
        p.drifting = false
        p.charge = 0
        tapDrift = false
    }

    private func stepPlayer(_ dt: Float, _ c: Controls) {
        var p = player
        let k = track.curvature(at: p.s)
        let sp = p.v / RaceSim.vmax
        let lat = dt * RaceSim.hw * 2 * sp
        let steer = c.steer

        // A short brake tap followed by steering also starts a drift.
        if c.brake { brakeHeld += dt } else {
            if brakeHeld > 0 && brakeHeld < 0.32 { tapTimer = 0.4 }
            brakeHeld = 0
        }
        tapTimer -= dt

        if !p.drifting {
            if c.drift && steer != 0 && sp > 0.35 {
                p.drifting = true; p.driftDir = steer; p.charge = 0; tapDrift = false
            } else if tapTimer > 0 && steer != 0 && sp > 0.5 {
                p.drifting = true; p.driftDir = steer; p.charge = 0; tapDrift = true; release = 0
            }
        } else {
            var end = false
            if tapDrift {
                if steer != p.driftDir { release += dt; if release > 0.28 { end = true } } else { release = 0 }
                if c.drift { tapDrift = false }
            } else if !c.drift {
                end = true
            }
            if sp < 0.28 { end = true }
            if end { finishDrift(&p) }
        }

        var cf = RaceSim.cf
        if p.drifting {
            cf *= 0.48
            p.d += lat * p.driftDir * (1 + 0.9 * steer * p.driftDir)
            p.charge += dt * sp * (abs(k) * RaceSim.ku >= 1.5 ? 1 : 0.35)
            let target = p.driftDir * (0.34 + 0.12 * steer * p.driftDir)
            p.slip += (target - p.slip) * min(1, dt * 7)
        } else {
            p.d += lat * steer
            p.slip += (steer * 0.05 - p.slip) * min(1, dt * 6)
        }
        p.d -= dt * k * p.v * p.v * cf
        p.steerVis += (steer - p.steerVis) * min(1, dt * 10)

        if p.boost > 0 { p.boost -= dt }
        let cap = RaceSim.vmax * (p.boost > 0 ? 1.18 : 1) * (p.drifting ? 0.965 : 1)
        p.braking = c.brake && phase != .finished
        if p.braking {
            p.v += RaceSim.brk * dt
        } else if c.accel {
            p.v += RaceSim.acc * dt * (p.boost > 0 ? 2.4 : 1) * (p.drifting ? 0.55 : 1) * (1 - 0.3 * sp)
        } else {
            p.v += RaceSim.dec * dt
        }
        if p.v > cap { p.v = max(cap, p.v - RaceSim.vmax * 0.35 * dt) }
        p.v = max(0, p.v)

        p.wall = 0
        if abs(p.d) > RaceSim.lim {
            let sg: Float = p.d > 0 ? 1 : -1
            p.d = sg * RaceSim.lim
            p.wall = sg
            if p.v > RaceSim.vmax * 0.3 { p.v -= RaceSim.vmax * 0.95 * dt }
        }

        for i in rivals.indices {
            let dz = track.delta(rivals[i].s, p.s)
            guard abs(dz) < 4.6 && abs(rivals[i].d - p.d) < 2.0 else { continue }
            if dz > 0 && p.v > rivals[i].v {
                p.v = rivals[i].v * 0.94
                p.d += (p.d > rivals[i].d ? 1 : -1) * 0.3
                rivals[i].v = min(rivals[i].v * 1.02, RaceSim.vmax * 1.05)
                if bumpCool <= 0 { events.append(.bump); bumpCool = 0.4 }
            } else if dz <= 0 && rivals[i].v > p.v {
                rivals[i].v = p.v * 0.94
                rivals[i].d += (rivals[i].d > p.d ? 1 : -1) * 0.3
            }
        }

        let mv = p.v * dt
        p.s = track.wrap(p.s + mv)
        p.dist += mv
        let lp = Int(floor(p.dist / track.length))
        if lp > lap && lp >= 1 {
            lapTimes.append(raceTime - lapStart)
            lapStart = raceTime
            if phase == .racing {
                if lp == RaceSim.laps - 1 { events.append(.finalLap) } else if lp < RaceSim.laps { events.append(.lap(lp + 1)) }
            }
            lap = lp
        }
        player = p
    }

    private func stepAI(_ i: Int, _ dt: Float) {
        var c = rivals[i]
        var ca: Float = 0
        var a: Float = 0
        while a < 60 { ca = max(ca, abs(track.curvature(at: c.s + a)) * RaceSim.ku); a += 6 }
        var t = RaceSim.vmax * c.skill * (1 - ca * 0.018)
        if phase != .attract {
            let gap = (c.dist - player.dist) / track.length
            t *= 1 + clampf(-gap * 0.15, -0.03, 0.05)
        }
        if c.finished { t *= 0.8 }
        c.v += clampf(t - c.v, -RaceSim.vmax * 0.5 * dt, RaceSim.acc * 0.75 * dt)
        c.braking = c.v > t + 1.5

        let k = track.curvature(at: c.s)
        let cu = abs(k) * RaceSim.ku
        var tx = c.lane * (cu > 1 ? 0.4 : 1) + (cu > 1 ? sgn(k) * 2.4 : 0)
        let me = c
        func avoid(_ o: Racer) {
            let dz = track.delta(o.s, me.s)
            if dz > 0 && dz < 28 && abs(o.d - me.d) < 2.4 && o.v < me.v + 3 { tx = o.d + (me.d >= o.d ? 3 : -3) }
        }
        avoid(player)
        for j in rivals.indices where j != i { avoid(rivals[j]) }
        tx = clampf(tx, -6.3, 6.3)
        let move = clampf((tx - c.d) / RaceSim.hw, -1, 1) * dt * 1.6 * RaceSim.hw
        c.d += move
        c.steerVis += (clampf(move / max(dt, 1e-4) / 4, -1, 1) - c.steerVis) * min(1, dt * 6)
        c.drifting = cu >= 4 && c.v > RaceSim.vmax * 0.6
        c.slip += ((c.drifting ? sgn(k) * 0.3 : 0) - c.slip) * min(1, dt * 4)

        let mv = c.v * dt
        c.s = track.wrap(c.s + mv)
        c.dist += mv
        rivals[i] = c
    }

    /// Autopilot used for the title-screen demo, the cool-down lap and testing.
    private func bot() -> Controls {
        let p = player
        var ka: Float = 0
        var a: Float = 0
        while a < 70 {
            let kk = track.curvature(at: p.s + a)
            if abs(kk) > abs(ka) { ka = kk }
            a += 4
        }
        var tx = clampf(sgn(ka) * min(abs(ka) * RaceSim.ku / 5, 1) * 0.55 * RaceSim.hw, -5, 5)
        for r in rivals {
            let dz = track.delta(r.s, p.s)
            if dz > 0 && dz < 25 && abs(r.d - tx) < 2.4 { tx = r.d + (r.d > 0 ? -3.2 : 3.2) }
        }
        var steer: Float = p.d < tx - 0.4 ? 1 : (p.d > tx + 0.4 ? -1 : 0)
        let k = track.curvature(at: p.s)
        let sp = p.v / RaceSim.vmax
        let wantDrift = (abs(k) * RaceSim.ku >= 3.2 || (p.drifting && abs(ka) * RaceSim.ku >= 2)) && sp > 0.55
        if !p.drifting && wantDrift && steer == 0 { steer = sgn(k) }
        return Controls(steer: steer, accel: true, brake: false, drift: wantDrift)
    }
}
