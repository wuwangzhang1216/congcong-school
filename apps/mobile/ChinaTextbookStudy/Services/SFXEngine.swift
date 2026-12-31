import AVFoundation
import Foundation

/// Original, locally rendered mono effects. The UI commits one action; a serial
/// audio worker builds the clip and schedules it on a stable player graph.
final class SFXEngine {
    static let shared = SFXEngine()
    static let rewardAccentMilliseconds = 119

    /// 跨分区约定的事件名(Wave F):其他分区按 `play(_ sfx: SFX, pitchStep:)` 调用。
    enum SFX: String, CaseIterable, Sendable {
        case correct, wrong, guidedRetry, tap, place, remove, complete, star, heartLoss, combo, unlock, progressTick
        // Wave F(ios-feel-10/12)
        case pairMatch      // 配对成功:上行双音(支持 pitchStep 连对升调)
        case purchase       // 商店购买:收银双音
        case questClaim     // 任务领奖:短双音
        case chestOpen      // 开宝箱:上行琶音 + shimmer
    }

    /// 兼容旧名 —— 早期代码以 `Sound` 引用该枚举。
    typealias Sound = SFX

    private let output = Output()
    private static let sampleRate = 44_100.0
    @MainActor private var pendingVerdict: Task<Void, Never>?

    @MainActor func cancelPendingVerdict() {
        pendingVerdict?.cancel()
        pendingVerdict = nil
    }

    private init() {}

    #if DEBUG && targetEnvironment(simulator)
    static func isolatedForTests() -> SFXEngine { SFXEngine() }
    var renderedFrames: AVAudioFramePosition { get async { await output.renderedFrames } }
    #endif

    @MainActor
    func play(_ sfx: SFX, pitchStep: Int = 0, praiseDelayMS: Int? = nil) {
        guard !StudyActionFeedback.capture(sfx, pitchStep: pitchStep),
              SettingsStore.shared.effectsEnabled else { return }
        let key = Clip(sound: sfx, step: min(8, max(0, pitchStep)), praiseDelayMS: praiseDelayMS)
        let level: Float = AudioPlayer.shared.isPlaying ? 0.46 : 1
        let isVerdict = [.correct, .combo, .wrong, .guidedRetry].contains(sfx)
        let session = AudioSessionCoordinator.shared
        let activation = isVerdict && AudioPlayer.shared.allowsAutoNarration
            ? session.rewardActivation() : session.effectActivation()
        let expiry = ContinuousClock.now.advanced(by: .milliseconds(400))
        if isVerdict { cancelPendingVerdict() }
        let work = Task.detached(priority: .userInitiated) { [output] in
            guard await output.prepare(key), await activation.value, !Task.isCancelled,
                  ContinuousClock.now < expiry else { return }
            if !isVerdict {
                guard await SettingsStore.shared.effectsEnabled else { return }
            }
            if await output.play(key, level: level) { return }
            // An interrupted route may need one retry. Never schedule a stale
            // verdict over the next answer.
            await session.invalidateAfterInterruption()
            guard await session.ensureAmbient(), await SettingsStore.shared.effectsEnabled,
                  !Task.isCancelled, ContinuousClock.now < expiry else { return }
            _ = await output.play(key, level: level)
        }
        if isVerdict { pendingVerdict = work }
    }

    /// Prepare immutable PCM before check, without activating a user's audio
    /// session or ducking any other app. Yield between clips to prioritize taps.
    @MainActor
    func prepareAnswerSounds() async {
        guard SettingsStore.shared.effectsEnabled else { return }
        for key in Clip.answers {
            guard !Task.isCancelled else { return }
            _ = await output.prepare(key)
        }
    }

    private struct Clip: Hashable, Sendable {
        let sound: SFX
        let step: Int
        let praiseDelayMS: Int?

        static let answers: [Clip] = {
            var list = [Clip(sound: .wrong, step: 0, praiseDelayMS: nil),
                        Clip(sound: .guidedRetry, step: 0, praiseDelayMS: nil)]
            for step in 0...8 {
                for delay in [nil, AnswerReaction.ordinaryDelayMS, AnswerReaction.celebrationDelayMS] {
                    list.append(Clip(sound: .correct, step: step, praiseDelayMS: delay))
                }
                if [2, 4, 8].contains(step) {
                    for delay in [nil, AnswerReaction.celebrationDelayMS] {
                        list.append(Clip(sound: .combo, step: step, praiseDelayMS: delay))
                    }
                }
            }
            return list
        }()
    }

    /// No engine, player node or buffer crosses this actor's boundary.
    /// Keep overlapping sounds on separate nodes and never tear down a
    /// short clip by wall-clock time before the hardware has rendered it.
    private actor Output {
        private let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        private var cache: [Clip: AVAudioPCMBuffer] = [:]
        private var engine: AVAudioEngine?
        private var players: [AVAudioPlayerNode] = []
        private var cursor = 0

        #if DEBUG && targetEnvironment(simulator)
        var renderedFrames: AVAudioFramePosition {
            guard !players.isEmpty else { return 0 }
            let last = players[(cursor + players.count - 1) % players.count]
            guard let clock = last.lastRenderTime else { return 0 }
            return last.playerTime(forNodeTime: clock)?.sampleTime ?? 0
        }
        #endif

        func prepare(_ key: Clip) -> Bool {
            if cache[key] != nil { return true }
            let samples = SFXEngine.samples(for: key.sound, pitchStep: key.step, praiseDelayMS: key.praiseDelayMS)
            let length = AVAudioFrameCount(samples.count)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: length),
                  let channel = buffer.floatChannelData?[0] else { return false }
            buffer.frameLength = length
            samples.withUnsafeBufferPointer { source in
                if let base = source.baseAddress { channel.update(from: base, count: samples.count) }
            }
            cache[key] = buffer
            return true
        }

        func play(_ key: Clip, level: Float) -> Bool {
            guard let buffer = cache[key] else { return false }
            if engine?.isRunning != true {
                let next = AVAudioEngine()
                let route = next.outputNode.outputFormat(forBus: 0)
                guard route.sampleRate > 0, route.channelCount > 0 else { return false }
                let pool = (0..<6).map { _ in AVAudioPlayerNode() }
                for player in pool {
                    next.attach(player)
                    next.connect(player, to: next.mainMixerNode, format: format)
                }
                next.prepare()
                do {
                    try next.start()
                } catch {
                    print("[SFXEngine] start failed: \(error)")
                    return false
                }
                engine = next
                players = pool
                cursor = 0
            }
            guard engine?.isRunning == true, !Task.isCancelled else { return false }
            let player = players[cursor]
            cursor = (cursor + 1) % players.count
            player.volume = level
            player.scheduleBuffer(buffer, at: nil, options: .interrupts)
            if !player.isPlaying { player.play() }
            return player.isPlaying
        }
    }

    // MARK: - Event model

    /// A single synthesis event (one oscillator burst).
    private struct SynthEvent {
        var startTime: Double = 0        // seconds from "now"
        var duration: Double = 0.3
        var frequency: Double = 440
        var endFrequency: Double?         // for glide
        var volume: Float = 0.25
        var attack: Double = 0.004
        var waveform: Waveform = .sine
        var modRatio: Double?             // FM: modulator freq = freq * modRatio
        var modDepth: Double?             // FM: modulation amplitude (Hz)
    }

    private enum Waveform {
        case sine, triangle, noise
    }

    // MARK: - Thickening helpers (ios-feel-11)

    /// 3–8ms 白噪 click 瞬态:给关键音一个「敲击感」的起振,类似打击乐的 attack。
    private static func click(at start: Double = 0, volume: Float = 0.11) -> SynthEvent {
        SynthEvent(startTime: start, duration: 0.005, frequency: 1000,
                   volume: volume, attack: 0.0004, waveform: .noise)
    }

    /// 轻微 detune 双振荡器:把整组事件抬高几音分、压低音量后叠回原事件,
    /// 两组振荡器间的缓慢拍频让音色更「厚」—— 纯代码,无音频资源。
    private static func detuned(_ events: [SynthEvent], cents: Double = 7, gain: Float = 0.32) -> [SynthEvent] {
        let ratio = pow(2.0, cents / 1200.0)
        return events.map { e in
            var d = e
            d.frequency *= ratio
            if let end = d.endFrequency { d.endFrequency = end * ratio }
            d.volume *= gain
            return d
        }
    }

    // MARK: - Sound definitions (ported from sfx.ts)

    private static func buildEvents(for sound: SFX, step: Double) -> [SynthEvent] {
        switch sound {
        case .correct, .combo, .wrong, .guidedRetry:
            // Normally read from the app bundle. If an install is incomplete,
            // keep a single quiet interaction cue and never play stale assets.
            return buildEvents(for: .tap, step: 0)

        case .tap:
            return [
                click(volume: 0.063),
                SynthEvent(duration: 0.100, frequency: 970, endFrequency: 690,
                           volume: 0.25, attack: 0.0015),
                SynthEvent(duration: 0.042, frequency: 492, endFrequency: 326,
                           volume: 0.095, attack: 0.002),
            ]
        case .place:
            return [click(volume: 0.06),
                    SynthEvent(duration: 0.115, frequency: 510, endFrequency: 840, volume: 0.23, attack: 0.002)]
        case .remove:
            return [SynthEvent(duration: 0.11, frequency: 740, endFrequency: 345, volume: 0.19)]
        case .complete:
            // Victory: C5-E5-G5-C6 arpeggio,增厚同 correct(ios-feel-11)。
            let notes: [(Double, Double)] = [(523.25, 0), (659.25, 0.12), (783.99, 0.24), (1046.5, 0.36)]
            let arp = notes.map { freq, t in
                SynthEvent(startTime: t, duration: 0.6, frequency: freq,
                           volume: 0.28, modRatio: 3.01, modDepth: 160)
            }
            let shimmer = [
                SynthEvent(startTime: 0.36, duration: 0.8, frequency: 2093,
                           volume: 0.14, modRatio: 4.2, modDepth: 80)
            ]
            return arp + detuned(arp, gain: 0.28) + shimmer + [click(volume: 0.10)]

        case .star:
            // Two bright bells A6 → E7,增厚(ios-feel-11)。
            let bells = [
                SynthEvent(startTime: 0, duration: 0.28, frequency: 1760,
                           volume: 0.28, modRatio: 3.5, modDepth: 100),
                SynthEvent(startTime: 0.08, duration: 0.32, frequency: 2637,
                           volume: 0.22, modRatio: 3.5, modDepth: 90),
            ]
            return bells + detuned(bells, cents: 6, gain: 0.30) + [click(volume: 0.09)]

        case .heartLoss:
            // Descending bell + triangle glide
            return [
                SynthEvent(startTime: 0, duration: 0.35, frequency: 523.25,
                           volume: 0.24, modRatio: 2.8, modDepth: 140),
                SynthEvent(startTime: 0.05, duration: 0.38, frequency: 440,
                           endFrequency: 220, volume: 0.18, attack: 0.005,
                           waveform: .triangle),
            ]

        case .unlock:
            // Rich C6 harmonics
            let fundamental = 1046.5
            return [1.0, 2.0, 3.01].enumerated().map { i, mult in
                SynthEvent(startTime: Double(i) * 0.02, duration: 0.9,
                           frequency: fundamental * mult,
                           volume: Float(0.22 / Double(i + 1)),
                           modRatio: 3.5, modDepth: 120)
            } + [
                SynthEvent(startTime: 0.06, duration: 1.0, frequency: 523.25,
                           volume: 0.10, modRatio: 2.01, modDepth: 80)
            ]

        case .progressTick:
            // Very short ding
            return [
                SynthEvent(startTime: 0, duration: 0.08, frequency: 1760,
                           volume: 0.12, modRatio: 3.01, modDepth: 60),
            ]

        case .pairMatch:
            // 配对成功(ios-feel-10):E5→A5 上行双音,比 correct 轻快短促,
            // 供连连看 / 配对题连击时叠 pitchStep 升调。
            return [
                SynthEvent(startTime: 0, duration: 0.20, frequency: 659.25,
                           volume: 0.22, modRatio: 3.01, modDepth: 110),
                SynthEvent(startTime: 0.07, duration: 0.30, frequency: 880.0,
                           volume: 0.26, modRatio: 3.01, modDepth: 130),
            ]

        case .purchase:
            // 商店购买(ios-feel-12):收银「叮-叮」双音,B5→E6,
            // 开头一点白噪 click,像硬币落进存钱罐。
            return [
                click(volume: 0.10),
                SynthEvent(startTime: 0, duration: 0.18, frequency: 987.77,
                           volume: 0.24, modRatio: 4.0, modDepth: 90),
                SynthEvent(startTime: 0.09, duration: 0.34, frequency: 1318.51,
                           volume: 0.26, modRatio: 4.0, modDepth: 110),
            ]

        case .questClaim:
            // 任务领奖(ios-feel-12):G5→C6 短双音 —— 比 complete 轻,
            // 天天听也不腻。
            return [
                SynthEvent(startTime: 0, duration: 0.20, frequency: 783.99,
                           volume: 0.26, modRatio: 3.01, modDepth: 140),
                SynthEvent(startTime: 0.08, duration: 0.32, frequency: 1046.5,
                           volume: 0.28, modRatio: 3.01, modDepth: 150),
            ]

        case .chestOpen:
            // 开宝箱(ios-feel-12):C5-E5-G5-C6 快速上行琶音 + 双层高频 shimmer。
            let notes: [(Double, Double)] = [(523.25, 0), (659.25, 0.08), (783.99, 0.16), (1046.5, 0.24)]
            let arp = notes.map { freq, t in
                SynthEvent(startTime: t, duration: 0.5, frequency: freq,
                           volume: 0.26, modRatio: 3.01, modDepth: 150)
            }
            let shimmer = [
                SynthEvent(startTime: 0.24, duration: 0.7, frequency: 2093,
                           volume: 0.12, modRatio: 4.5, modDepth: 70),
                SynthEvent(startTime: 0.32, duration: 0.6, frequency: 3135.96,
                           volume: 0.07, modRatio: 5.0, modDepth: 50),
            ]
            return arp + shimmer
        }
    }

    /// Render the longer resonant effects offline (scripts/media/render-answer-sounds.py).
    /// This keeps the first answer off the CPU-intensive oscillator path and
    /// lets one cached buffer ring out while speech starts on its own player.
    static func verdictSamples(for sound: SFX, pitchStep: Int) -> [Float]? {
        let name: String
        switch sound {
        case .correct: name = "correct-\(min(8, max(0, pitchStep)))"
        case .combo: name = "combo-\(pitchStep >= 8 ? 8 : pitchStep >= 4 ? 4 : 2)"
        case .wrong, .guidedRetry: name = sound.rawValue
        default: return nil
        }
        guard let url = Bundle.main.url(forResource: "cc-" + name, withExtension: "wav"),
              let file = try? AVAudioFile(forReading: url),
              file.processingFormat.sampleRate == sampleRate,
              file.processingFormat.channelCount == 1, file.length > 0,
              let pcm = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                         frameCapacity: AVAudioFrameCount(file.length)) else { return nil }
        do { try file.read(into: pcm) } catch { return nil }
        guard let channel = pcm.floatChannelData?[0], pcm.frameLength == file.length else { return nil }
        return Array(UnsafeBufferPointer(start: channel, count: Int(pcm.frameLength)))
    }

    /// A sample-aligned gain curve on this cue alone. The early double hit
    /// stays intact. A later tap, the narration and the system volume are
    /// independent of the tail of this answer.
    private static func makeRoomForSpeech(_ pcm: inout [Float], after delay: Int) {
        guard delay == AnswerReaction.ordinaryDelayMS || delay == AnswerReaction.celebrationDelayMS else { return }
        func index(_ offset: Int) -> Int {
            min(pcm.count, Int((Double(delay + offset) * sampleRate / 1_000).rounded()))
        }
        func ramp(_ range: Range<Int>, from start: Double, to end: Double) {
            guard !range.isEmpty else { return }
            let ratio = pow(end / start, 1.0 / Double(range.count))
            var gain = start
            for i in range {
                pcm[i] *= Float(gain)
                gain *= ratio
            }
        }
        let low = pow(10.0, -6.0 / 20)
        let tail = pow(10.0, -3.0 / 20)
        ramp(index(-10)..<index(45), from: 1, to: low)
        ramp(index(45)..<index(290), from: low, to: low)
        ramp(index(290)..<index(580), from: low, to: tail)
        ramp(index(580)..<pcm.count, from: tail, to: tail)
    }

    /// Render outside the audio callback so startup never races the first
    /// transient. Tests inspect this exact PCM, including the output gain.
    static func samples(for sound: SFX, pitchStep: Int = 0, praiseDelayMS: Int? = nil) -> [Float] {
        let sr = sampleRate
        if var clip = verdictSamples(for: sound, pitchStep: pitchStep) {
            if let delay = praiseDelayMS, sound == .correct || sound == .combo {
                makeRoomForSpeech(&clip, after: delay)
            }
            return clip
        }
        let steps = Double(min(8, max(0, pitchStep)))
        let events = buildEvents(for: sound, step: steps)
        let ratio = pow(2.0, steps / 12.0)
        let end = events.map { $0.startTime + $0.duration }.max() ?? 0
        var result = [Float](repeating: 0, count: Int(ceil(end * sr)))
        for var event in events {
            event.frequency *= ratio
            if let target = event.endFrequency { event.endFrequency = target * ratio }
            var phase = 0.0
            var modPhase = 0.0
            var noiseState: UInt32 = 0x9E3779B9
            let attackSamples = Int(event.attack * sr)
            let startSample = Int(event.startTime * sr)
            let length = Int(event.duration * sr)
            let fadeSamples = min(length / 4, Int(0.003 * sr))
            for activeSample in 0..<length {
                let t = Double(activeSample) / sr
                let progress = t / event.duration

                // Frequency (with optional glide)
                let freq: Double
                if let endFreq = event.endFrequency {
                    freq = event.frequency * pow(endFreq / event.frequency, progress)
                } else {
                    freq = event.frequency
                }

                // Amplitude envelope: attack → sustain → exponential decay
                let env: Float
                if activeSample < attackSamples {
                    env = event.volume * Float(activeSample) / Float(max(1, attackSamples))
                } else {
                    // Exponential decay from peak to near-zero
                    let decayProgress = (t - event.attack) / (event.duration - event.attack)
                    env = event.volume * Float(exp(-4.0 * decayProgress))
                }

                // Generate sample
                var sample: Float
                if let modRatio = event.modRatio, let modDepth = event.modDepth {
                    // FM synthesis: carrier + modulator
                    let modFreq = freq * modRatio
                    let modEnv = modDepth * exp(-3.0 * progress) // Modulation decays faster
                    let modSignal = sin(modPhase * 2.0 * .pi)
                    let carrierFreq = freq + modEnv * modSignal
                    sample = env * Float(sin(phase * 2.0 * .pi))

                    phase += carrierFreq / sr
                    modPhase += modFreq / sr
                } else {
                    // Simple oscillator
                    switch event.waveform {
                    case .sine:
                        sample = env * Float(sin(phase * 2.0 * .pi))
                    case .triangle:
                        let p = phase.truncatingRemainder(dividingBy: 1.0)
                        sample = env * Float(2.0 * abs(2.0 * p - 1.0) - 1.0)
                    case .noise:
                        // White-noise click transient (ios-feel-11)
                        noiseState ^= noiseState << 13
                        noiseState ^= noiseState >> 17
                        noiseState ^= noiseState << 5
                        sample = env * (Float(noiseState) / Float(UInt32.max) * 2.0 - 1.0)
                    }
                    phase += freq / sr
                }

                // Exponential tails retain a small DC step at the cut. Taper
                // each partial to zero to avoid clicks between short sounds.
                if activeSample >= length - fadeSamples {
                    sample *= Float(length - 1 - activeSample) / Float(fadeSamples)
                }
                result[startSample + activeSample] += sample * 0.55
            }
        }
        return result
    }
}
