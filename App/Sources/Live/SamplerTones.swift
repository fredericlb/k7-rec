// Notes sounded by an AVAudioUnitSampler over the bundled SONiVOX bank, piano program (docs/training.md).
import AVFoundation
import RehearsalAudio

@MainActor
final class SamplerTones: TonePlaying {
    private let engine = AVAudioEngine()
    private let sampler = AVAudioUnitSampler()
    private var ready = false
    /// Bumped on every rest, so a note scheduled before it never sounds after.
    private var generation = 0

    private func start() -> Bool {
        if ready, engine.isRunning { return true }
        guard let bank = Bundle.main.url(forResource: "sonivox", withExtension: "sf2") else { return false }
        do {
            try AudioSessionConfig.activate()
            if !ready {
                engine.attach(sampler)
                engine.connect(sampler, to: engine.mainMixerNode, format: nil)
                try sampler.loadSoundBankInstrument(at: bank, program: 0, bankMSB: UInt8(kAUSampler_DefaultMelodicBankMSB), bankLSB: UInt8(kAUSampler_DefaultBankLSB))
                ready = true
            }
            try engine.start()
            return true
        } catch { return false }
    }

    func play(_ keys: [Int], after delay: TimeInterval, length: TimeInterval) {
        guard start() else { return }
        let mine = generation
        Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard let self, mine == generation else { return }
            for key in keys { sampler.startNote(UInt8(max(0, min(127, key))), withVelocity: 90, onChannel: 0) }
            try? await Task.sleep(for: .seconds(length))
            guard mine == generation else { return }
            for key in keys { sampler.stopNote(UInt8(max(0, min(127, key))), onChannel: 0) }
        }
    }

    func rest() {
        generation += 1
        guard ready else { return }
        for key in 0..<128 { sampler.stopNote(UInt8(key), onChannel: 0) }
        engine.pause()
        AudioSessionConfig.deactivate()
    }
}
