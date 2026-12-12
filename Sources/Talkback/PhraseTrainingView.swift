import AVFoundation
import SwiftUI

struct PhraseTrainingView: View {
    var model: Model
    var rule: KeywordRule
    @Environment(\.dismiss) private var dismiss
    private var coach: PhraseCoach { model.phraseCoach }
    @State private var deviceID: AudioDeviceID = 0
    @State private var taking = false
    @State private var finishRequested = false
    private var device: InputDevice? { model.devices.first { $0.id == deviceID } }
    private var inputs: [ChannelConfig] {
        let available = model.running ? model.phraseChannels : model.channels.filter {
            (0..<(device?.inputChannels ?? 0)).contains($0.channelIndex)
        }
        return available.filter { rule.channelFilter == nil || $0.id == rule.channelFilter }
    }
    private var profile: PhraseVoice? {
        model.keywordMatcher.rules.first { $0.id == rule.id }?.phraseVoice
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Train “\(rule.keyword)”").font(.title2.bold())
            if let profile {
                Toggle("Use voice detection to fire this rule", isOn: Binding(get: { profile.live }, set: { live in
                    var updated = profile
                    updated.live = live
                    save(updated)
                }))
                Text("In rehearsal, transcript matches still fire the rule. Live voice mode listens for the trained sound anywhere on eligible channels.")
                    .font(.caption)
                Button("Remove voice training") { save(nil) }
            }
            Text("Record six separate takes on your talkback mic. Start each take just before speaking. This rule is muted while this panel is open.")
            if !model.running {
                Picker("Training device", selection: $deviceID) {
                    if device == nil { Text("Select device").tag(AudioDeviceID(0)) }
                    ForEach(model.devices) { Text($0.name).tag($0.id) }
                }.disabled(taking || !coach.takes.isEmpty)
            }
            if inputs.isEmpty {
                Text(model.running
                     ? "No active channel matches this rule. Stop listening to choose a training device."
                     : "No matching input. Check the device, channel mapping and rule filter in Preferences and Rules.")
                    .foregroundStyle(.orange)
            } else {
                Picker("Training input", selection: Binding(get: { coach.channel }, set: { coach.channel = $0 })) {
                    ForEach(inputs) { Text("\($0.name) · Input \($0.channelIndex + 1)").tag(Optional($0.id)) }
                }.disabled(taking || !coach.takes.isEmpty)
                if !coach.takes.isEmpty {
                    Text("Undo all takes to change inputs.").font(.caption).foregroundStyle(.secondary)
                } else if inputs.count == 1 {
                    Text("Only one configured input matches this rule and device.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Text("\(coach.takes.count) of 6 takes accepted").monospacedDigit()
            Text(coach.message).font(.caption)
            HStack {
                Button(coach.recording ? "Finish take" : taking ? "Opening mic…" : "Record take") {
                    if coach.recording { finishRequested = true } else { taking = true }
                }
                .disabled(model.busy || (taking && !coach.recording) || !inputs.contains { $0.id == coach.channel } || coach.takes.count >= PhraseVoice.takeCount)
                Button("Undo take") { _ = coach.takes.popLast(); coach.message = "" }
                    .disabled(coach.takes.isEmpty || taking)
                Spacer()
                Button("Close") { dismiss() }
                Button("Save six takes") {
                    guard let trained = PhraseVoice(coach.takes) else { return }
                    save(trained)
                    dismiss()
                }.disabled(taking || coach.takes.count != PhraseVoice.takeCount)
            }
        }
        .padding(24).frame(width: 520)
        .onAppear {
            deviceID = model.deviceID
            resetInput()
        }
        .onChange(of: inputs) { _, channels in
            if !channels.contains(where: { $0.id == coach.channel }) {
                resetInput()
            }
        }
        .onChange(of: deviceID) { _, _ in resetInput() }
        .task(id: taking) {
            guard taking else { return }
            defer { taking = false }
            await recordTake()
        }
        .onChange(of: model.sharing.isViewer) { _, viewer in if viewer { dismiss() } }
        .onChange(of: model.running) { _, _ in dismiss() }
    }

    private func resetInput() {
        taking = false
        coach.reset()
        coach.editing = rule.id
        coach.channel = inputs.first(where: { $0.isEnabled })?.id ?? inputs.first?.id
        coach.message = ""
    }

    private func recordTake() async {
        guard let channel = inputs.first(where: { $0.id == coach.channel }) else { return }
        // A live session already polls this channel. Otherwise open just the mic for this take.
        let capture = model.running ? nil : AudioCapture()
        defer { capture?.stop() }
        if let capture {
            guard let device else { return }
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                coach.message = "Allow microphone access in System Settings › Privacy & Security › Microphone."
                return
            }
            guard !Task.isCancelled, !model.running, !model.busy, !model.sharing.isViewer else { return }
            do {
                try capture.startTraining(device: device.id, channel: channel)
            } catch {
                coach.message = error.localizedDescription
                return
            }
        }
        finishRequested = false
        coach.startTake()
        let deadline = ContinuousClock.now + .seconds(5)
        while coach.recording && !Task.isCancelled {
            // Let the pending tap buffer reach the coach before trimming the final word.
            if finishRequested {
                try? await Task.sleep(for: .milliseconds(125))
                guard !Task.isCancelled else { return }
            }
            if let input = capture?.phraseInput(for: channel.id) {
                coach.poll(input: input, channel: channel, rules: []) { _ in }
            }
            if finishRequested { coach.finishTake() }
            if coach.recording && ContinuousClock.now >= deadline {
                coach.recording = false
                coach.message = "Audio stopped arriving. Check the input and try again."
            }
            if coach.recording { try? await Task.sleep(for: .milliseconds(25)) }
        }
    }

    private func save(_ profile: PhraseVoice?) {
        guard let i = model.keywordMatcher.rules.firstIndex(where: { $0.id == rule.id }) else { return }
        model.keywordMatcher.rules[i].phraseVoice = profile
        model.hasUnsavedChanges = true
        model.saveConfig()
    }
}
