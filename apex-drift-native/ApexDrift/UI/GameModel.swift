import Foundation
import SwiftUI
import Observation

struct HUDMessage: Identifiable {
    let id = UUID()
    let text: String
    let color: Color
    var life: Float
    let total: Float
    let size: CGFloat
}

struct HUDState {
    var rank = 8
    var lap = 1
    var time: Float = 0
    var best: Float?
    var kmh = 0
    var speedRatio: Float = 0
    var drifting = false
    var charge: Float = 0
    var boost: Float = 0
    var standings: [String] = []
    var countdown = false
}

struct ResultRow: Identifiable {
    let id = UUID()
    let pos: Int
    let name: String
    let time: Float
    let isPlayer: Bool
}

struct ResultInfo {
    let stage: Int
    let rank: Int
    let time: Float
    let laps: [Float]
    let rows: [ResultRow]
    var cleared: Bool { rank <= 3 }
    var allClear: Bool { cleared && stage == STAGES.count - 1 }
}

enum Screen { case title, loading, race, paused, result }

func fmtTime(_ t: Float) -> String {
    let m = Int(t / 60), s = t - Float(m * 60)
    return String(format: "%d'%05.2f", m, s).replacingOccurrences(of: ".", with: "\"")
}

@MainActor @Observable final class GameModel {
    var screen: Screen = .title
    var selectedStage = 0
    var unlocked: Int
    var best: [Int: Float] = [:]
    var autoAccel: Bool { didSet { UserDefaults.standard.set(autoAccel, forKey: "autoAccel") } }
    var muted: Bool { didSet { UserDefaults.standard.set(muted, forKey: "muted"); audio.muted = muted } }
    var hud = HUDState()
    var messages: [HUDMessage] = []
    var result: ResultInfo?
    var loadError: String?

    @ObservationIgnored let scene = RaceScene()
    @ObservationIgnored let input = InputState()
    @ObservationIgnored let audio = AudioSynth()
    @ObservationIgnored private var sim: RaceSim?
    @ObservationIgnored private var tracks: [Int: TrackData] = [:]
    @ObservationIgnored private var resultDelay: Float = 0

    init() {
        let d = UserDefaults.standard
        unlocked = max(1, d.integer(forKey: "unlocked"))
        autoAccel = d.object(forKey: "autoAccel") as? Bool ?? true
        muted = d.bool(forKey: "muted")
        for i in 0..<STAGES.count where d.float(forKey: "best\(i)") > 0 { best[i] = d.float(forKey: "best\(i)") }
        selectedStage = min(unlocked, STAGES.count) - 1
        audio.muted = muted
    }

    private func track(_ stage: Int) -> TrackData {
        if let t = tracks[stage] { return t }
        let t = TrackData(def: STAGES[stage])
        tracks[stage] = t
        return t
    }

    /// Title screen: autopilot demo of the selected stage behind the menu.
    func showTitle() async {
        screen = .loading
        await prepare(stage: selectedStage, attract: true)
        screen = .title
    }

    func selectStage(_ i: Int) async {
        guard i < unlocked, i != selectedStage else { return }
        selectedStage = i
        await showTitle()
    }

    func startRace(_ stage: Int) async {
        audio.start()
        selectedStage = stage
        result = nil
        screen = .loading
        await prepare(stage: stage, attract: false)
        screen = .race
    }

    private func prepare(stage: Int, attract: Bool) async {
        await Task.yield()
        let t = track(stage)
        if scene.loadedStage != stage {
            do { try scene.load(stage: stage, track: t) } catch { loadError = "\(error)" }
        }
        sim = RaceSim(track: t, stage: stage, attract: attract)
        audio.song = stage
        messages = []
        resultDelay = 2.6
        if let sim { scene.sync(sim: sim, dt: 1 / 60) }
    }

    func togglePause() {
        switch screen {
        case .race: screen = .paused; audio.engineLevel = 0
        case .paused: screen = .race
        default: break
        }
    }

    func quitToTitle() { Task { await showTitle() } }

    // MARK: per-frame

    func tick(_ rawDt: Float) {
        guard let sim, screen != .loading, screen != .paused else { return }
        let dt = min(rawDt, 1 / 20)
        let steps = dt > 1 / 50 ? 2 : 1
        let c = input.read(autoAccel: autoAccel)
        for _ in 0..<steps { sim.update(dt / Float(steps), input: c) }
        handleEvents(sim)
        scene.sync(sim: sim, dt: dt)
        updateAudio(sim)
        updateHUD(sim, dt: dt)
        if sim.phase == .finished && screen == .race {
            resultDelay -= dt
            if resultDelay <= 0 { finish(sim) }
        }
    }

    private func say(_ t: String, _ c: Color, _ life: Float = 1.2, size: CGFloat = 1) {
        messages.removeAll { $0.text == t }
        messages.append(HUDMessage(text: t, color: c, life: life, total: life, size: size))
    }

    private func handleEvents(_ sim: RaceSim) {
        let racing = screen == .race
        for e in sim.events where racing {
            switch e {
            case .count(let n): say("\(n)", .white, 0.9, size: 2); audio.beep(440, 0.18)
            case .go: say("GO!", Color(red: 0.49, green: 1, blue: 0.69), 1, size: 2); audio.beep(880, 0.4)
            case .lap(let n): say("LAP \(n)", .white)
            case .finalLap: say("FINAL LAP", Color(red: 1, green: 0.82, blue: 0.12), 1.6, size: 1.3)
            case .boost: say("BOOST!", Color(red: 0.22, green: 0.91, blue: 1), 0.9); audio.beep(990, 0.12)
            case .bump: scene.bump(); audio.beep(110, 0.08)
            case .finish(let r): say(r <= 3 ? "GOAL!" : "FINISH", Color(red: 1, green: 0.82, blue: 0.12), 2.4, size: 2); audio.beep(660, 0.5)
            }
        }
        sim.events.removeAll()
    }

    private func updateAudio(_ sim: RaceSim) {
        let p = sim.player
        let active = screen == .race
        let sp = p.v / RaceSim.vmax
        let gears: [Float] = [0, 0.18, 0.36, 0.55, 0.75, 1.3]
        var g = 0
        while g < 4 && sp > gears[g + 1] { g += 1 }
        let rpm = clampf((sp - gears[g]) / (gears[g + 1] - gears[g]), 0, 1)
        audio.engineRPM = sim.phase == .countdown ? 0.25 : 0.35 + rpm * 0.55 + Float(g) * 0.03
        audio.engineLevel = active ? 1 : (screen == .title ? 0.25 : 0)
        audio.skid = active && p.drifting ? 0.5 + 0.5 * sp : 0
        audio.scrape = active && p.wall != 0 && sp > 0.1 ? 0.6 : 0
    }

    private func updateHUD(_ sim: RaceSim, dt: Float) {
        for i in messages.indices { messages[i].life -= dt }
        messages.removeAll { $0.life <= 0 }
        let p = sim.player
        var h = HUDState()
        h.rank = sim.phase == .finished ? sim.finishRank : sim.rank
        h.lap = min(RaceSim.laps, max(1, Int(floor(p.dist / sim.track.length)) + 1))
        h.time = p.finished ? p.finishTime : sim.raceTime
        h.best = sim.lapTimes.min()
        h.kmh = Int(p.v * 3.6)
        h.speedRatio = p.v / RaceSim.vmax
        h.drifting = p.drifting
        h.charge = min(p.charge / 3, 1)
        h.boost = max(0, p.boost / 2.2)
        h.standings = sim.all.sorted { $0.dist > $1.dist }.map { $0.name }
        h.countdown = sim.phase == .countdown
        hud = h
    }

    private func finish(_ sim: RaceSim) {
        let rank = sim.finishRank
        let laps = Array(sim.lapTimes.prefix(RaceSim.laps))
        var rows = sim.all.map { r -> (String, Float, Bool) in
            let t: Float = r.name == "YOU" ? r.finishTime
                : (r.finished ? r.finishTime : sim.raceTime + (sim.raceLength - r.dist) / max(r.v, 10))
            return (r.name, t, r.name == "YOU")
        }.sorted { $0.1 < $1.1 }
        if let idx = rows.firstIndex(where: { $0.2 }), idx != rank - 1 {
            let me = rows.remove(at: idx)
            rows.insert(me, at: min(rank - 1, rows.count))
        }
        let info = ResultInfo(stage: sim.stage, rank: rank, time: sim.player.finishTime, laps: laps,
                              rows: rows.enumerated().map { ResultRow(pos: $0.offset + 1, name: $0.element.0, time: $0.element.1, isPlayer: $0.element.2) })
        if info.cleared {
            if sim.stage + 2 > unlocked && sim.stage + 1 < STAGES.count {
                unlocked = sim.stage + 2
                UserDefaults.standard.set(unlocked, forKey: "unlocked")
            }
            if best[sim.stage].map({ info.time < $0 }) ?? true {
                best[sim.stage] = info.time
                UserDefaults.standard.set(info.time, forKey: "best\(sim.stage)")
            }
        }
        result = info
        screen = .result
    }
}
