import SwiftUI

struct KeywordRulesView: View {
    var model: Model
    @State private var showingAddSheet = false
    @State private var trainingRule: KeywordRule?
    @State private var editingRule: KeywordRule?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Cue rules").font(.title3.bold())
                Spacer()
                Button("WING FOH preset") {
                    model.keywordMatcher.rules.append(KeywordRule(keyword: "Front of House", action: .wingLampFlash, cooldownSeconds: 3.2))
                    saveRules()
                }.disabled(model.keywordMatcher.rules.contains { $0.action == .wingLampFlash && $0.keyword.lowercased() == "front of house" })
                Button("Add rule…") { showingAddSheet = true }
            }.padding(18)
            Divider()
            if model.keywordMatcher.rules.isEmpty {
                ContentUnavailableView {
                    Label("No cue rules", systemImage: "bolt")
                } actions: {
                    Button("Load default rules") {
                        model.keywordMatcher.rules = AppConfig.default.rules
                        saveRules()
                    }
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.keywordMatcher.rules) { rule in
                            ruleRow(rule)
                            Divider()
                        }
                    }.padding(.horizontal, 18)
                }
            }
        }
        .frame(minWidth: 640, minHeight: 360)
        .sheet(isPresented: $showingAddSheet) {
            RuleEditSheet(channels: model.channels, onSave: { newRule in
                model.keywordMatcher.rules.append(newRule)
                saveRules()
                showingAddSheet = false
            }, onCancel: {
                showingAddSheet = false
            })
        }
        .sheet(item: $trainingRule, onDismiss: { model.phraseCoach.reset() }) { rule in
            PhraseTrainingView(model: model, rule: rule).sessionStyle()
        }
        .sheet(item: $editingRule) { rule in
            RuleEditSheet(initialRule: rule, channels: model.channels, onSave: { updated in
                if let idx = model.keywordMatcher.rules.firstIndex(where: { $0.id == updated.id }) {
                    var revised = updated
                    if revised.keyword == rule.keyword { revised.phraseVoice = rule.phraseVoice }
                    model.keywordMatcher.rules[idx] = revised
                    saveRules()
                }
                editingRule = nil
            }, onCancel: {
                editingRule = nil
            })
        }
    }

    private func saveRules() {
        model.hasUnsavedChanges = true
        model.saveConfig()
    }

    private func ruleRow(_ rule: KeywordRule) -> some View {
        let channel = model.channels.first { $0.id == rule.channelFilter }
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(rule.keyword).font(.headline)
                Text(actionDescription(rule.action, followAudioCh: rule.followAudioChannel))
                Text([channel?.name ?? (rule.channelFilter == nil ? "All channels" : "Missing channel"),
                      rule.matchMode.rawValue.capitalized, rule.caseSensitive ? "Case sensitive" : nil,
                      String(format: "%.1f s cooldown", rule.cooldownSeconds)].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if let voice = rule.phraseVoice {
                    Text((voice.live ? "Voice trigger" : "Voice rehearsal") + (model.phraseCoach.lastMatch[rule.id].map { " · Last heard " + $0 } ?? ""))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button(rule.phraseVoice == nil ? "Train voice…" : "Voice settings…") { trainingRule = rule }
                .disabled(model.busy || model.sharing.isViewer)
            Button("Test") { model.testRule(rule) }
            Button("Edit…") { editingRule = rule }
            Menu {
                Button("Delete rule", role: .destructive) {
                    model.keywordMatcher.rules.removeAll { $0.id == rule.id }
                    saveRules()
                }
            } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
            Toggle(rule.keyword, isOn: Binding(get: { rule.enabled }, set: { enabled in
                guard let index = model.keywordMatcher.rules.firstIndex(where: { $0.id == rule.id }) else { return }
                model.keywordMatcher.rules[index].enabled = enabled
                saveRules()
            })).labelsHidden().tint(.green).controlSize(.small)
        }.padding(.vertical, 15)
    }

    private func actionDescription(_ action: TriggerAction, followAudioCh: Bool) -> String {
        let chSuffix = followAudioCh ? " [MIDI Ch follows spoken audio input]" : ""
        switch action {
        case .midiNoteOn(let ch, let note, let vel):
            return "MIDI Note On: Ch \(ch + 1), Note \(note), Vel \(vel)\(chSuffix)"
        case .midiNoteOff(let ch, let note, let vel):
            return "MIDI Note Off: Ch \(ch + 1), Note \(note), Vel \(vel)\(chSuffix)"
        case .midiCC(let ch, let ctrl, let val):
            return "MIDI CC: Ch \(ch + 1), CC \(ctrl), Val \(val)\(chSuffix)"
        case .midiProgramChange(let ch, let prog):
            return "MIDI Program Change: Ch \(ch + 1), Prog \(prog)\(chSuffix)"
        case .midiMSC(let dev, let fmt, let cmd, let cue, let list):
            let c = cue ?? "-"
            let l = list.map { "/\($0)" } ?? ""
            return "MSC: Dev \(dev), Fmt \(fmt), Cmd \(cmd), Cue \(c)\(l)"
        case .wingLampFlash:
            return "WING Lamp: \(model.midiEngine.lampFlash.summary), then off"
        case .flashWindow:
            return "Visual Alert (Flash Screen)"
        }
    }
}

// MARK: - Rule Edit Sheet

struct RuleEditSheet: View {
    var initialRule: KeywordRule?
    var channels: [ChannelConfig]
    var onSave: (KeywordRule) -> Void
    var onCancel: () -> Void

    @State private var keyword: String = ""
    @State private var matchMode: MatchMode = .contains
    @State private var caseSensitive: Bool = false
    @State private var cooldownSeconds: Double = 1.0
    @State private var selectedChannelFilter: UUID? = nil
    @State private var followAudioChannel: Bool = false

    enum ActionType: String, CaseIterable, Identifiable {
        case noteOn = "MIDI Note On"
        case noteOff = "MIDI Note Off"
        case cc = "MIDI Control Change"
        case programChange = "MIDI Program Change"
        case msc = "MIDI Show Control (MSC)"
        case wingLamp = "WING Lamp Flash"
        case flash = "Visual Alert"

        var id: String { rawValue }
    }

    @State private var selectedActionType: ActionType = .noteOn
    @State private var midiChannel: Int = 1
    @State private var noteNumber: Int = 60
    @State private var velocity: Int = 127
    @State private var controllerNumber: Int = 1
    @State private var ccValue: Int = 127
    @State private var programNumber: Int = 1
    @State private var mscDeviceID: Int = 1
    @State private var mscCommandFormat: Int = 1
    @State private var mscCommand: Int = 1
    @State private var mscCueNumber: String = "1"
    @State private var mscCueList: String = ""

    init(
        initialRule: KeywordRule? = nil,
        channels: [ChannelConfig] = [],
        onSave: @escaping (KeywordRule) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.initialRule = initialRule
        self.channels = channels
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(spacing: 16) {
            Text(initialRule == nil ? "New cue rule" : "Edit cue rule")
                .font(.title3.bold()).frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            Form {
                Section("Phrase") {
                    TextField("Spoken phrase", text: $keyword)

                    Picker("Match Mode", selection: $matchMode) {
                        Text("Contains phrase anywhere").tag(MatchMode.contains)
                        Text("Exact line match").tag(MatchMode.exact)
                        Text("Starts with keyword").tag(MatchMode.prefix)
                    }

                    Picker("Channel Filter", selection: $selectedChannelFilter) {
                        Text("All channels").tag(UUID?.none)
                        ForEach(channels) { ch in
                            Text(ch.name).tag(UUID?.some(ch.id))
                        }
                    }

                    Toggle("Case sensitive", isOn: $caseSensitive).tint(.green)

                    HStack {
                        Text("Cooldown")
                        Slider(value: $cooldownSeconds, in: 0.2...10.0, step: 0.1)
                        Text(String(format: "%.1fs", cooldownSeconds))
                            .monospacedDigit()
                            .frame(width: 45)
                    }
                }

                Section("Action") {
                    Picker("Action Type", selection: $selectedActionType) {
                        ForEach(ActionType.allCases) { type in
                            Text(type.rawValue).tag(type)
                        }
                    }

                    switch selectedActionType {
                    case .noteOn, .noteOff:
                        Toggle("Dynamic: Outgoing MIDI Channel matches spoken audio track", isOn: $followAudioChannel)
                            .font(.system(size: 12))

                        if !followAudioChannel {
                            Stepper("Static MIDI Channel: \(midiChannel)", value: $midiChannel, in: 1...16)
                        }
                        Stepper("Note Number: \(noteNumber)", value: $noteNumber, in: 0...127)
                        Stepper("Velocity: \(velocity)", value: $velocity, in: 0...127)

                    case .cc:
                        Toggle("Dynamic: Outgoing MIDI Channel matches spoken audio track", isOn: $followAudioChannel)
                            .font(.system(size: 12))

                        if !followAudioChannel {
                            Stepper("Static MIDI Channel: \(midiChannel)", value: $midiChannel, in: 1...16)
                        }
                        Stepper("Controller Number: \(controllerNumber)", value: $controllerNumber, in: 0...127)
                        Stepper("Value: \(ccValue)", value: $ccValue, in: 0...127)

                    case .programChange:
                        Toggle("Dynamic: Outgoing MIDI Channel matches spoken audio track", isOn: $followAudioChannel)
                            .font(.system(size: 12))

                        if !followAudioChannel {
                            Stepper("Static MIDI Channel: \(midiChannel)", value: $midiChannel, in: 1...16)
                        }
                        Stepper("Program Number: \(programNumber)", value: $programNumber, in: 0...127)

                    case .msc:
                        Stepper("Device ID (0-127): \(mscDeviceID)", value: $mscDeviceID, in: 0...127)
                        Picker("Command", selection: $mscCommand) {
                            Text("GO (0x01)").tag(1)
                            Text("STOP (0x02)").tag(2)
                            Text("RESUME (0x03)").tag(3)
                            Text("FIRE MACRO (0x07)").tag(7)
                            Text("GO OFF (0x0B)").tag(11)
                        }
                        TextField(mscCommand == 7 ? "Macro number (0-127)" : "Cue Number (optional, e.g. '1', '10.5')", text: $mscCueNumber)
                        TextField("Cue List (optional)", text: $mscCueList)

                    case .wingLamp:
                        Text("Uses the flash pattern in MIDI Settings.")
                            .font(.caption)
                    case .flash:
                        Text("Flashes a high-visibility alert border across the LiveCue window.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)

            HStack {
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save Rule") {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(keyword.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal)
            .padding(.bottom)
        }
        .padding(16)
        .frame(minWidth: 520, minHeight: 550)
        .sessionStyle()
        .onAppear {
            if let r = initialRule {
                keyword = r.keyword
                matchMode = r.matchMode
                caseSensitive = r.caseSensitive
                cooldownSeconds = r.cooldownSeconds
                selectedChannelFilter = r.channelFilter
                followAudioChannel = r.followAudioChannel
                switch r.action {
                case .midiNoteOn(let ch, let n, let v):
                    selectedActionType = .noteOn
                    midiChannel = Int(ch) + 1
                    noteNumber = Int(n)
                    velocity = Int(v)
                case .midiNoteOff(let ch, let n, let v):
                    selectedActionType = .noteOff
                    midiChannel = Int(ch) + 1
                    noteNumber = Int(n)
                    velocity = Int(v)
                case .midiCC(let ch, let c, let val):
                    selectedActionType = .cc
                    midiChannel = Int(ch) + 1
                    controllerNumber = Int(c)
                    ccValue = Int(val)
                case .midiProgramChange(let ch, let p):
                    selectedActionType = .programChange
                    midiChannel = Int(ch) + 1
                    programNumber = Int(p)
                case .midiMSC(let dev, let fmt, let cmd, let cue, let list):
                    selectedActionType = .msc
                    mscDeviceID = Int(dev)
                    mscCommandFormat = Int(fmt)
                    mscCommand = Int(cmd)
                    mscCueNumber = cue ?? ""
                    mscCueList = list ?? ""
                case .wingLampFlash:
                    selectedActionType = .wingLamp
                case .flashWindow:
                    selectedActionType = .flash
                }
            }
        }
    }

    private func save() {
        let action: TriggerAction
        switch selectedActionType {
        case .noteOn:
            action = .midiNoteOn(channel: UInt8(midiChannel - 1), note: UInt8(noteNumber), velocity: UInt8(velocity))
        case .noteOff:
            action = .midiNoteOff(channel: UInt8(midiChannel - 1), note: UInt8(noteNumber), velocity: UInt8(velocity))
        case .cc:
            action = .midiCC(channel: UInt8(midiChannel - 1), controller: UInt8(controllerNumber), value: UInt8(ccValue))
        case .programChange:
            action = .midiProgramChange(channel: UInt8(midiChannel - 1), program: UInt8(programNumber))
        case .msc:
            let cue = mscCueNumber.isEmpty ? nil : mscCueNumber
            let list = mscCueList.isEmpty ? nil : mscCueList
            action = .midiMSC(deviceID: UInt8(mscDeviceID), commandFormat: UInt8(mscCommandFormat), command: UInt8(mscCommand), cueNumber: cue, cueList: list)
        case .wingLamp:
            action = .wingLampFlash
        case .flash:
            action = .flashWindow
        }

        let rule = KeywordRule(
            id: initialRule?.id ?? UUID(),
            keyword: keyword.trimmingCharacters(in: .whitespaces),
            enabled: initialRule?.enabled ?? true,
            caseSensitive: caseSensitive,
            matchMode: matchMode,
            action: action,
            cooldownSeconds: cooldownSeconds,
            channelFilter: selectedChannelFilter,
            followAudioChannel: followAudioChannel
        )
        onSave(rule)
    }
}
