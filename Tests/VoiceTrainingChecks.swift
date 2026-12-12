import AVFoundation

// Exercise the training-only feeder from a cold start on each take.
@main struct VoiceTrainingChecks {
    @MainActor static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        let coach = PhraseCoach()
        let channel = ChannelConfig(name: "Test")
        var rule = KeywordRule(keyword: "Front of House", action: .flashWindow)
        coach.editing = rule.id
        coach.channel = channel.id
        var hits = 0

        func play(_ name: String, training: Bool) throws {
            let file = try AVAudioFile(forReading: directory.appendingPathComponent(name + ".aiff"))
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024)!
            let feeder = ChannelFeeder(channel: 0, target: training ? nil : file.processingFormat)
            _ = feeder.phraseInput.drain(enabled: true)
            if training { coach.startTake() }
            while file.framePosition < file.length {
                try file.read(into: buffer, frameCount: 1024)
                let converted = feeder.feed(buffer)
                precondition((converted == nil) == training)
                coach.poll(input: feeder.phraseInput, channel: channel, rules: [rule]) { _ in hits += 1 }
            }
            if training { coach.finishTake() }
        }

        for rate in [150, 154, 158, 162, 166, 170] {
            try play(String(rate), training: true)
            precondition(coach.message != "Audio interrupted. Repeat this take.")
        }
        precondition(coach.takes.count == 6 && hits == 0, coach.message)
        let voice = try JSONEncoder().encode(PhraseVoice(coach.takes)!)
        rule.phraseVoice = try JSONDecoder().decode(PhraseVoice.self, from: voice)
        coach.reset()
        try play("other", training: false)
        precondition(hits == 0)
        try play("160", training: false)
        precondition(hits == 1)
        print("PASS: six cold starts, profile round trip, unrelated phrase and fresh match")
    }
}
