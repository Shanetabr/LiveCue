import Foundation
import Observation

@Observable @MainActor
final class PhraseCoach {
    var editing: UUID?
    var channel: UUID?
    var recording = false
    var message = ""
    var takes: [PhraseTake] = []
    var lastMatch: [UUID: String] = [:]
    @ObservationIgnored private var frames: [(bands: [Float], level: Float)] = []
    @ObservationIgnored private var streams: [UUID: Stream] = [:]
    @ObservationIgnored private var lastFire: [UUID: Date] = [:]

    private final class Stream {
        let features = PhraseFeatures()
        var history: PhraseTake = []
        var latched: Set<UUID> = []
    }

    func reset() {
        streams.removeAll()
        editing = nil
        recording = false
        takes = []
        frames = []
    }

    func startTake() {
        if let channel { streams[channel] = nil }
        frames.removeAll()
        recording = true
        message = "Say the phrase once, then finish the take."
    }

    func finishTake() {
        guard recording else { return }
        recording = false
        let peak = frames.map(\.level).max() ?? 0
        let floor = max(0.0008, peak * 0.06)
        guard peak > 0.002,
              let start = frames.firstIndex(where: { $0.level >= floor }),
              let end = frames.lastIndex(where: { $0.level >= floor }) else {
            message = "No clear signal. Check the selected mic and try again."
            return
        }
        let sample = frames[start...end].map(\.bands)
        guard PhraseVoice.valid(sample) else {
            message = "Use a phrase lasting about 0.2–3 seconds. Try again."
            return
        }
        if !takes.isEmpty && !takes.contains(where: { PhraseVoice.distance($0, sample) < 0.45 }) {
            message = "That take sounded different. Check the mic and repeat the same phrase."
            return
        }
        takes.append(sample)
        message = takes.count == PhraseVoice.takeCount ? "Six takes ready. Save to begin rehearsal detection." : "Take accepted."
    }

    func poll(input: PhraseInput, channel config: ChannelConfig, rules: [KeywordRule], onMatch: (KeywordRule) -> Void) {
        let candidates = rules.filter { $0.enabled && $0.phraseVoice != nil && ($0.channelFilter == nil || $0.channelFilter == config.id) }
        let training = editing != nil && channel == config.id
        let active = training || !candidates.isEmpty
        let (audio, rate, gap) = input.drain(enabled: active)
        guard active else { streams[config.id] = nil; return }
        if gap {
            streams[config.id] = nil
            if training && recording {
                recording = false
                message = "Audio interrupted. Repeat this take."
            }
        }
        guard !audio.isEmpty else { return }
        let stream = streams[config.id] ?? Stream()
        streams[config.id] = stream
        stream.features.process(audio, rate: rate) { bands, level in
            if training && recording {
                frames.append((bands, level))
                if frames.count >= 150 { finishTake() }
            }
            stream.history.append(level < 0.0008 ? Array(repeating: 0, count: 16) : bands)
            if stream.history.count > 112 { stream.history.removeFirst() }
            for rule in candidates where editing != rule.id {
                guard let voice = rule.phraseVoice else { continue }
                guard voice.matches(stream.history) else {
                    stream.latched.remove(rule.id)
                    continue
                }
                guard stream.latched.insert(rule.id).inserted else { continue }
                let now = Date()
                guard now.timeIntervalSince(lastFire[rule.id] ?? .distantPast) >= rule.cooldownSeconds else { continue }
                lastFire[rule.id] = now
                lastMatch[rule.id] = "\(config.name) · \(now.formatted(date: .omitted, time: .standard))"
                onMatch(rule)
            }
        }
    }
}
