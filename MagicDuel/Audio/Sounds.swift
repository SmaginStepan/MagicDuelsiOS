import AVFoundation
import DuelEngine

/// The game's sound effects (see the Android audio/SOUNDS.md for their sources; ui/Sounds.kt). Every
/// effect can have a few variants; one is picked at random and its pitch varies a little, so repeated
/// sounds don't feel mechanical. Nothing plays while `enabled` is false (Options → Sound effects).
///
/// Android's SoundPool is a pool of voices here: player → varispeed (pitch) → mixer (volume).
final class Sounds {
    enum Fx: CaseIterable {
        case cast, launch, launchFire, launchWater, launchEarth, launchAir, launchLightning, freeze, pop,
             wallBreak, wallShards, refresh, hitFire, hitWater, hitEarth, hitAir, hitShadow,
             uiClick, uiMenu, uiToggle, uiBack, win, lose

        var files: [String] {
            switch self {
            case .cast: return ["sfx_cast"]
            case .launch: return ["sfx_launch"]
            case .launchFire: return ["sfx_launch_fire"]
            case .launchWater: return ["sfx_launch_water"]
            case .launchEarth: return ["sfx_launch_earth"]
            case .launchAir: return ["sfx_launch_air"]
            case .launchLightning: return ["sfx_launch_lightning"]
            case .freeze: return ["sfx_freeze_1", "sfx_freeze_2"]
            case .pop: return ["sfx_pop_1", "sfx_pop_2"]
            // A wall breaking: a heavy glass crash, layered with an icy shatter.
            case .wallBreak: return ["sfx_wall_break_1", "sfx_wall_break_2"]
            case .wallShards: return ["sfx_wall_shards_1", "sfx_wall_shards_2"]
            case .refresh: return ["sfx_refresh"]
            case .hitFire: return ["sfx_hit_fire_1", "sfx_hit_fire_2"]
            case .hitWater: return ["sfx_hit_water_1", "sfx_hit_water_2"]
            case .hitEarth: return ["sfx_hit_earth_1", "sfx_hit_earth_2"]
            case .hitAir: return ["sfx_hit_air_1", "sfx_hit_air_2"]
            case .hitShadow: return ["sfx_hit_shadow"]
            case .uiClick: return ["sfx_ui_click"]
            case .uiMenu: return ["sfx_ui_menu"]
            case .uiToggle: return ["sfx_ui_toggle"]
            case .uiBack: return ["sfx_ui_back"]
            case .win: return ["sfx_win"]
            case .lose: return ["sfx_lose"]
            }
        }
    }

    private static let MAX_STREAMS = 10

    private final class Voice {
        let player = AVAudioPlayerNode()
        let pitch = AVAudioUnitVarispeed()
        let volume = AVAudioMixerNode()
        var busyUntil: TimeInterval = 0
        var startedAt: TimeInterval = 0
    }

    var enabled = true
    #if DEBUG
    /// Set by the preview video capture: gets every effect (file, volume, pitch) instead of the speaker.
    var capture: ((String, Float, Float) -> Void)?
    #endif

    private let engine = AVAudioEngine()
    private var voices: [Voice] = []
    private var buffers: [Fx: [AVAudioPCMBuffer]] = [:]

    init() {
        // Game sounds follow the silent switch and play over the user's music.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        for fx in Fx.allCases { buffers[fx] = fx.files.compactMap(Sounds.load) }
        guard let format = buffers[.cast]?.first?.format else { return }
        for _ in 0..<Sounds.MAX_STREAMS {
            let v = Voice()
            engine.attach(v.player)
            engine.attach(v.pitch)
            engine.attach(v.volume)
            engine.connect(v.player, to: v.pitch, format: format)
            engine.connect(v.pitch, to: v.volume, format: format)
            engine.connect(v.volume, to: engine.mainMixerNode, format: format)
            voices.append(v)
        }
        engine.prepare()
        resume()
    }

    private static func load(_ name: String) -> AVAudioPCMBuffer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "caf"),
              let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil else {
            assertionFailure("missing sound \(name)")
            return nil
        }
        return buffer
    }

    /// Plays `fx` at `volume` (0..1) with a slightly random pitch.
    func play(_ fx: Fx, _ volume: Float = 1) {
        #if DEBUG
        if let capture {
            if let name = fx.files.randomElement() { capture(name, volume.clamped(0, 1), Float.random(in: 0.94..<1.06)) }
            return
        }
        #endif
        if !enabled || voices.isEmpty { return }
        guard let buffer = buffers[fx]?.randomElement() else { return }
        if !engine.isRunning { resume() } // after a call or another interruption
        if !engine.isRunning { return }
        let now = ProcessInfo.processInfo.systemUptime
        // A free voice, else the one playing the longest.
        let v = voices.first { $0.busyUntil <= now } ?? voices.min { $0.startedAt < $1.startedAt }!
        let rate = Float.random(in: 0.94..<1.06)
        v.player.stop()
        v.pitch.rate = rate
        v.volume.outputVolume = volume.clamped(0, 1)
        v.player.scheduleBuffer(buffer)
        v.player.play()
        v.startedAt = now
        v.busyUntil = now + Double(buffer.frameLength) / buffer.format.sampleRate / Double(rate)
    }

    /// A shot of `e` is launched: each element has its own sound; shadow keeps the shared one.
    func launch(_ e: Element, _ volume: Float = 1) {
        switch e {
        case .fire: play(.launchFire, volume)
        case .water: play(.launchWater, volume)
        case .earth: play(.launchEarth, volume)
        case .air: play(.launchAir, volume)
        case .lightning: play(.launchLightning, volume)
        case .shadow: play(.launch, volume)
        }
    }

    /// Magic of `e` hits a mage.
    func hit(_ e: Element, _ volume: Float = 1) {
        switch e {
        case .fire: play(.hitFire, volume)
        case .water: play(.hitWater, volume)
        case .earth: play(.hitEarth, volume)
        case .air, .lightning: play(.hitAir, volume)
        case .shadow: play(.hitShadow, volume)
        }
    }

    func pause() {
        engine.pause()
    }

    func resume() {
        if voices.isEmpty || engine.isRunning { return }
        try? engine.start()
    }
}
