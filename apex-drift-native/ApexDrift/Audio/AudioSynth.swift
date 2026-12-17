import Foundation
import AVFoundation

/// Fully synthesized audio: engine, tyre squeal, wall scrape, beeps and an original looping track.
/// Parameters are plain floats written from the main thread and read on the render thread
/// (benign races are acceptable for sound parameters).
final class AudioSynth {
    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode?
    private var sr: Float = 44100

    // controls
    var engineRPM: Float = 0        // 0…1
    var engineLevel: Float = 0
    var skid: Float = 0
    var scrape: Float = 0
    var musicOn = true
    var muted = false
    var song = 0
    private var beepFreq: Float = 0
    private var beepLen: Int = 0

    // render state
    private var ph1: Float = 0, ph2: Float = 0, lp: Float = 0, noiseState: UInt32 = 22222
    private var skidLP: Float = 0, scrapeLP: Float = 0, curRPM: Float = 0
    private var beepPh: Float = 0, beepT = 0
    private var stepSamples = 0, step = 0
    private var kickT = 1_000_000, hatT = 1_000_000, snT = 1_000_000, bassT = 1_000_000, arpT = 1_000_000
    private var kickPh: Float = 0, bassPh: Float = 0, arpPh: Float = 0, bassLP: Float = 0
    private var bassF: Float = 55, arpF: Float = 440

    private static let songs: [(root: Int, prog: [Int], bpm: Float)] = [(45, [0, 8, 10, 7], 142), (43, [0, 5, 3, 10], 136), (42, [0, 8, 3, 10], 150)]

    func start() {
        guard node == nil else { return }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        let out = engine.outputNode.inputFormat(forBus: 0)
        sr = Float(out.sampleRate > 0 ? out.sampleRate : 44100)
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: Double(sr), channels: 1) else { return }
        let n = AVAudioSourceNode(format: fmt) { [unowned self] _, _, frames, abl -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(abl)
            for f in 0..<Int(frames) {
                let s = self.muted ? 0 : self.sample()
                for b in buffers { b.mData?.assumingMemoryBound(to: Float.self)[f] = s }
            }
            return noErr
        }
        engine.attach(n)
        engine.connect(n, to: engine.mainMixerNode, format: fmt)
        engine.mainMixerNode.outputVolume = 0.8
        node = n
        try? engine.start()
    }

    func stop() { engine.pause() }
    func resume() { if node != nil { try? engine.start() } }

    func beep(_ freq: Float, _ seconds: Float) {
        beepFreq = freq
        beepLen = Int(seconds * sr)
        beepT = 0
    }

    @inline(__always) private func noise() -> Float {
        noiseState = noiseState &* 1664525 &+ 1013904223
        return Float(noiseState >> 9) / Float(1 << 22) - 1
    }

    @inline(__always) private func hz(_ midi: Int) -> Float { 440 * powf(2, Float(midi - 69) / 12) }

    private func sample() -> Float {
        var out: Float = 0
        // engine: saw + sub square through a one-pole low-pass
        curRPM += (engineRPM - curRPM) * 0.0008
        let f = 48 + curRPM * 150
        ph1 += f / sr; if ph1 >= 1 { ph1 -= 1 }
        ph2 += f * 0.5 / sr; if ph2 >= 1 { ph2 -= 1 }
        let raw = (ph1 * 2 - 1) * 0.6 + (ph2 < 0.5 ? 0.4 : -0.4)
        let cut = 0.05 + curRPM * 0.25
        lp += (raw - lp) * cut
        out += lp * engineLevel * 0.35

        let nz = noise()
        skidLP += (nz - skidLP) * 0.35
        out += (nz - skidLP) * skid * 0.22 * (0.7 + 0.3 * sinf(ph1 * 6.28))
        scrapeLP += (nz - scrapeLP) * 0.05
        out += scrapeLP * scrape * 0.9

        if beepT < beepLen {
            beepPh += beepFreq / sr; if beepPh >= 1 { beepPh -= 1 }
            let env = 1 - Float(beepT) / Float(beepLen)
            out += (beepPh < 0.5 ? 0.2 : -0.2) * env
            beepT += 1
        }

        if musicOn { out += music() * 0.5 }
        return max(-1, min(1, out))
    }

    private func music() -> Float {
        let sg = AudioSynth.songs[min(song, AudioSynth.songs.count - 1)]
        let per = Int(sr * 60 / sg.bpm / 4)
        if stepSamples <= 0 {
            stepSamples = per
            let s = step % 16, bar = (step / 16) % 4, ch = sg.prog[bar]
            if s % 4 == 0 { kickT = 0; kickPh = 0 }
            if s % 4 == 2 { hatT = 0 }
            if s == 4 || s == 12 { snT = 0 }
            let bn = [0, 0, 12, 0, 0, 12, 0, 7][s % 8]
            bassF = hz(sg.root - 12 + ch + bn); bassT = 0
            if s % 2 == 0 { arpF = hz(sg.root + 12 + ch + [0, 3, 7, 12, 15, 12, 7, 3][(s / 2) % 8]); arpT = 0 }
            step += 1
        }
        stepSamples -= 1
        var m: Float = 0
        let t = 1 / sr
        if kickT < Int(sr * 0.2) {
            let tt = Float(kickT) * t
            kickPh += (40 + 100 * expf(-tt * 30)) * t
            m += sinf(kickPh * 6.283) * expf(-tt * 14) * 0.55
            kickT += 1
        }
        if hatT < Int(sr * 0.05) { m += noise() * expf(-Float(hatT) * t * 90) * 0.06; hatT += 1 }
        if snT < Int(sr * 0.15) { m += noise() * expf(-Float(snT) * t * 22) * 0.16; snT += 1 }
        if bassT < per {
            bassPh += bassF * t; if bassPh >= 1 { bassPh -= 1 }
            bassLP += ((bassPh * 2 - 1) - bassLP) * 0.08
            m += bassLP * expf(-Float(bassT) * t * 6) * 0.3
            bassT += 1
        }
        if arpT < per * 2 {
            arpPh += arpF * t; if arpPh >= 1 { arpPh -= 1 }
            m += (arpPh < 0.5 ? 0.05 : -0.05) * expf(-Float(arpT) * t * 9)
            arpT += 1
        }
        return m
    }
}
