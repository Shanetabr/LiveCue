import AppKit
import AVFoundation
import CoreAudio
import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

@Observable
@MainActor
final class Model {
    let sharing = SessionLink()
    private(set) var transcriptEpoch = UUID()
    var devices: [InputDevice] = []
    var deviceID: AudioDeviceID = 0
    var channel = 0          // fallback single channel; counts from 0, shown from 1
    var running = false
    private(set) var paused = false
    @ObservationIgnored private var captureGeneration = UUID()
    var canControlTranscript: Bool { !sharing.isViewer && !busy }
    var busy = false         // starting or stopping
    var status = "Stopped"
    var level: Float = 0
    var audioInputStatus = "Audio input stopped"
    var lines: [Line] = [] // recent transcript window
    var archivedLineCount = 0
    var transcriptLineCount: Int { archivedLineCount + lines.count }
    @ObservationIgnored private var transcriptArchive = TranscriptArchive()

    private func archiveOlderLines() {
        guard lines.count > 600 else { return }
        do {
            try transcriptArchive.compact(&lines)
            archivedLineCount = transcriptArchive.count
        } catch {
            status = "Transcript archive failed; keeping history in memory: \(error.localizedDescription)"
        }
    }

    private func fullTranscript() throws -> [Line] {
        try transcriptArchive.readAll() + lines
    }

    private func resetTranscript() {
        transcriptEpoch = UUID()
        lines = []
        transcriptArchive = TranscriptArchive()
        archivedLineCount = 0
    }

    // Multi-channel runtime state (enforced max 6 channels)
    var channels: [ChannelConfig] = []
    var channelStates: [ChannelState] = []

    // MIDI & Keyword Triggering
    var midiEngine: MIDIEngine
    let phraseCoach = PhraseCoach()
    var phraseChannels: [ChannelConfig] { channels.filter { activeTranscribers[$0.id] != nil } }
    var keywordMatcher = KeywordMatcher()
    var triggerLogs: [TriggerLogItem] = []
    var lastTriggerBanner: String? = nil
    var lastTriggerFailed = false
    var flashTrigger = false

    /// Plain-language connection checks (stage Mac → network → bridge → WING).
    @ObservationIgnored let connectionTest: ConnectionTest

    // Document & Session State (Save / Save As / Open / Recent)
    var currentDocumentURL: URL? = nil
    var hasUnsavedChanges: Bool = false
    var recentDocumentURLs: [URL] = []
    var sessionCreatedAt: Date = Date()

    @ObservationIgnored
    private let capture = AudioCapture()
    @ObservationIgnored
    private var activeTranscribers: [UUID: Transcriber] = [:]
    @ObservationIgnored
    private let configManager = ConfigManager.shared
    @ObservationIgnored
    private var deviceMonitor: AudioDeviceMonitor?
    @ObservationIgnored
    private var meterTimer: Timer?
    @ObservationIgnored
    private var wasRunningBeforeDisconnect = false
    @ObservationIgnored
    private var disconnectedDeviceName: String?
    @ObservationIgnored
    private var disconnectedDeviceUID: String?
    private static let savedDeviceKey = "LiveCueAudioDeviceUID"

    var device: InputDevice? { devices.first { $0.id == deviceID } }
    var maxChannelsLimit: Int { AppConfig.maxChannelsLimit }

    var documentTitle: String {
        let name = currentDocumentURL?.deletingPathExtension().lastPathComponent ?? "Untitled Session"
        let dirty = hasUnsavedChanges ? " •" : ""
        return "\(name)\(dirty) — LiveCue"
    }

    var documentDisplayName: String {
        currentDocumentURL?.deletingPathExtension().lastPathComponent ?? "Untitled Session"
    }

    var isMicrophoneDenied: Bool = false

    init() {
        let engine = MIDIEngine()
        midiEngine = engine
        connectionTest = ConnectionTest(midi: engine)
        refreshDevices()
        loadConfig()
        loadRecentDocuments()
        checkMicrophoneAuthorization()
        setupDeviceMonitoring()
        setupCaptureRecovery()
        sharing.model = self
    }

    func checkMicrophoneAuthorization() {
        let authStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        isMicrophoneDenied = (authStatus == .denied || authStatus == .restricted)
    }

    func openMicrophonePrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Device Monitoring & Fault Tolerance

    private func setupDeviceMonitoring() {
        let monitor = AudioDeviceMonitor { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleDeviceChange()
            }
        }
        self.deviceMonitor = monitor
        monitor.start()
    }

    private func setupCaptureRecovery() {
        capture.onConfigurationChange = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self = self, self.running else { return }
                self.status = "Audio hardware clock/format changed. Recovering capture pipeline…"
                do {
                    try self.capture.restart()
                    let activeCount = self.channels.filter { $0.isEnabled }.count
                    self.status = "Listening to \(activeCount) channel(s) on \(self.device?.name ?? "interface")"
                } catch {
                    self.status = "Failed to recover audio capture: \(error.localizedDescription)"
                }
            }
        }
    }

    private func handleDeviceChange() {
        let previousID = deviceID
        let previousDevice = devices.first { $0.id == previousID }
        refreshDevices()

        let deviceStillPresent = devices.contains { $0.id == previousID }

        if !deviceStillPresent {
            // Selected audio device was unplugged or taken offline (e.g. Dante stopped)
            if running {
                wasRunningBeforeDisconnect = true
                disconnectedDeviceName = previousDevice?.name ?? "Audio Device"
                disconnectedDeviceUID = previousDevice?.uid
                status = "Audio interface '\(disconnectedDeviceName!)' disconnected. Waiting for reconnect…"
                capture.stop()
                stopMeterTimer()
                running = false
            }
        } else if wasRunningBeforeDisconnect {
            // Previously disconnected device has re-appeared. Match the exact device
            // (UID); fall back to the name only for devices without a UID.
            let uid = disconnectedDeviceUID ?? ""
            if let discName = disconnectedDeviceName,
               let reconnected = devices.first(where: { uid.isEmpty ? $0.name == discName : $0.uid == uid }) {
                deviceID = reconnected.id
                wasRunningBeforeDisconnect = false
                disconnectedDeviceName = nil
                disconnectedDeviceUID = nil
                status = "Interface '\(reconnected.name)' reconnected. Resuming capture…"
                Task {
                    await start()
                }
            }
        }
    }

    // MARK: - Configuration

    func loadConfig() {
        let config = configManager.load()
        keywordMatcher.rules = config.rules
        midiEngine.lampFlash = config.lampFlash ?? .default
        // Enforce max 6 channels limit
        channels = Array(config.channels.prefix(AppConfig.maxChannelsLimit))
        syncChannelStates()

        // Configure manual destinations in MIDIEngine
        for dest in config.manualMIDIDestinations {
            midiEngine.addManualDestination(name: dest.name, address: dest.address, port: dest.port)
        }
        if !config.selectedMIDIDestinationIDs.isEmpty {
            midiEngine.selectedDestinationIDs.formUnion(config.selectedMIDIDestinationIDs)
        }
        validateChannelsForCurrentDevice()
    }

    func syncChannelStates() {
        var newStates: [ChannelState] = []
        for ch in channels {
            let existing = channelStates.first(where: { $0.id == ch.id })
            var state = ChannelState(
                id: ch.id,
                name: ch.name,
                colorHex: ch.colorHex,
                channelIndex: ch.channelIndex,
                isEnabled: ch.isEnabled,
                level: existing?.level ?? 0,
                partial: existing?.partial ?? "",
                partialTime: existing?.partialTime ?? Date()
            )
            state.lastClip = existing?.lastClip
            state.lastInputClip = existing?.lastInputClip
            newStates.append(state)
        }
        channelStates = newStates
    }

    func saveConfig() {
        var manualDests: [ManualMIDIDestinationConfig] = []
        for d in midiEngine.destinations where d.isManual {
            manualDests.append(ManualMIDIDestinationConfig(name: d.name, address: d.address, port: d.port))
        }

        let config = AppConfig(
            rules: keywordMatcher.rules,
            manualMIDIDestinations: manualDests,
            selectedMIDIDestinationIDs: Array(midiEngine.selectedDestinationIDs),
            channels: Array(channels.prefix(AppConfig.maxChannelsLimit)),
            lampFlash: midiEngine.lampFlash
        )
        configManager.save(config)
    }

    func refreshDevices() {
        devices = AudioDevices.inputs()
        if device == nil {
            // Prefer the device chosen last time, then the system default input.
            let savedUID = UserDefaults.standard.string(forKey: Self.savedDeviceKey) ?? ""
            let preferred = AudioDevices.defaultInput()
            deviceID = devices.first { !savedUID.isEmpty && $0.uid == savedUID }?.id
                ?? devices.first { $0.id == preferred }?.id ?? devices.first?.id ?? 0
        }
        channel = min(channel, max(0, (device?.channels ?? 1) - 1))
    }

    /// Kept for callers; channel settings are no longer rewritten when a device has
    /// fewer inputs. Out-of-range channels are skipped at START instead.
    func validateChannelsForCurrentDevice() {}

    /// Enabled channels whose input number doesn't exist on the selected device.
    var channelsMissingOnDevice: [ChannelConfig] {
        guard let dev = device else { return [] }
        return channels.filter { $0.isEnabled && $0.channelIndex >= dev.inputChannels }
    }

    // MARK: - Metering Timer

    private func startMeterTimer() {
        stopMeterTimer()
        let timer = Timer(timeInterval: 0.033, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollLevels()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        meterTimer = timer
    }

    private func stopMeterTimer() {
        meterTimer?.invalidate()
        meterTimer = nil
        audioInputStatus = "Audio input stopped"
        level = 0
        for i in 0..<channelStates.count {
            channelStates[i].level = 0
        }
    }

    private func pollLevels() {
        guard running else { return }
        let input = capture.inputDiagnostics()
        if input.buffers == 0 {
            audioInputStatus = "\(capture.openedFormat): waiting for audio callbacks from selected device"
        } else if input.peak < 0.0001 {
            audioInputStatus = "\(capture.openedFormat): receiving audio buffers, signal below −80 dBFS"
        } else {
            audioInputStatus = "\(capture.openedFormat): signal on input \(input.strongestInput + 1)"
        }
        let overall = input.peak
        level = max(overall, level * 0.82)

        let now = Date()
        for i in 0..<channelStates.count {
            let chID = channelStates[i].id
            if let input = capture.phraseInput(for: chID), let config = channels.first(where: { $0.id == chID }) {
                phraseCoach.poll(input: input, channel: config, rules: keywordMatcher.rules) { rule in
                    if rule.phraseVoice?.live == true {
                        executeTrigger(rule: rule, channelName: config.name, channelIndex: config.channelIndex)
                    } else {
                        let item = TriggerLogItem(ruleKeyword: rule.keyword, description: "Voice rehearsal match", channelName: config.name)
                        triggerLogs.insert(item, at: 0)
                        if triggerLogs.count > 100 { triggerLogs.removeLast() }
                        hasUnsavedChanges = true
                    }
                }
            }
            let peak = capture.peak(for: chID)          // after gain: what the speech engine hears
            channelStates[i].level = max(peak, channelStates[i].level * 0.82)
            if peak >= Self.clipLevel { channelStates[i].lastClip = now }
            if capture.sourcePeak(for: chID) >= Self.clipLevel { channelStates[i].lastInputClip = now }
        }
    }

    /// Samples at or above this (−0.1 dBFS) count as clipping.
    static let clipLevel: Float = 0.989

    // MARK: - Gain

    /// Sets a channel's input gain in dB (−24…+24). Takes effect immediately while
    /// listening, and is saved with the channel.
    func setGain(_ dB: Double, for channelID: UUID) {
        guard let idx = channels.firstIndex(where: { $0.id == channelID }) else { return }
        let range = ChannelConfig.gainRange
        let value = (min(max(dB, range.lowerBound), range.upperBound) * 2).rounded() / 2   // 0.5 dB steps
        guard channels[idx].gainDB != value else { return }
        channels[idx].gainDB = value
        capture.setGain(dB: value, for: channelID)
        saveConfig()
    }

    // MARK: - Controls

    func toggle() {
        guard canControlTranscript else { return }
        if paused {
            paused = false
            status = "Stopped"
            return
        }
        busy = true
        Task {
            defer { busy = false }
            if running { await stop() } else { await start() }
        }
    }

    func togglePause() {
        guard canControlTranscript, running || paused else { return }
        busy = true
        Task {
            defer { busy = false }
            if paused {
                await start()
                paused = !running
            } else {
                paused = true
                await stop(discardPending: true)
                status = "Paused"
            }
        }
    }

    func confirmClear() {
        guard canControlTranscript else { return }
        let alert = NSAlert()
        alert.messageText = "Clear this session’s transcript?"
        alert.informativeText = "Listening will stop and all transcript lines will be cleared for everyone. Rules and the activity log will be kept."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Clear")
        guard alert.runModal() == .alertSecondButtonReturn, canControlTranscript else { return }
        busy = true
        Task {
            defer { busy = false }
            if running || !activeTranscribers.isEmpty { await stop(discardPending: true) }
            clear()
        }
    }

    func clear() {
        guard !sharing.isViewer else { return }
        wasRunningBeforeDisconnect = false
        paused = false
        resetTranscript()
        for i in channelStates.indices { channelStates[i].partial = "" }
        lastTriggerBanner = nil
        status = "Stopped"
        hasUnsavedChanges = true
    }

    private func start() async {
        guard !sharing.isViewer else { return }
        guard let device else {
            status = "No input device selected"
            return
        }

        let authStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        if authStatus == .notDetermined {
            status = "Requesting microphone permission…"
            let granted = await AVCaptureDevice.requestAccess(for: .audio)
            isMicrophoneDenied = !granted
            if !granted {
                status = "Microphone access denied. Open System Settings › Privacy & Security › Microphone."
                return
            }
        } else if authStatus == .denied || authStatus == .restricted {
            isMicrophoneDenied = true
            status = "Microphone access denied. Open System Settings › Privacy & Security › Microphone."
            return
        }
        isMicrophoneDenied = false
        status = "Initializing speech engines…"

        // Filter enabled channels and enforce maximum of 6 channels limit
        let enabled = Array(channels.filter { $0.isEnabled }.prefix(AppConfig.maxChannelsLimit))
        var targetConfigs = enabled.filter { $0.channelIndex < device.inputChannels }
        let skipped = enabled.filter { $0.channelIndex >= device.inputChannels }
        if targetConfigs.isEmpty && !skipped.isEmpty {
            status = "\(device.name) has \(device.inputChannels) input(s). Your channels use input \(skipped.map { String($0.channelIndex + 1) }.joined(separator: ", ")). Change them in Channels or pick another device."
            return
        }
        if targetConfigs.isEmpty {
            let fallback = ChannelConfig(id: UUID(), name: "Input \(channel + 1)", colorHex: "#00E575", channelIndex: channel, isEnabled: true)
            channels = [fallback]
            syncChannelStates()
            targetConfigs = [fallback]
        }

        captureGeneration = UUID()
        let generation = captureGeneration
        // Release previous engines before reconnecting or replacing a stopped capture.
        for transcriber in activeTranscribers.values { await transcriber.finish() }
        activeTranscribers.removeAll()
        do {
            var targets: [ChannelTarget] = []

            for config in targetConfigs {
                let transcriber = try await Transcriber.make { [weak self] text in
                    self?.status = "[\(config.name)]: \(text)"
                }

                activeTranscribers[config.id] = transcriber
                try await transcriber.start(
                    onResult: { [weak self] text, final in
                        guard self?.captureGeneration == generation else { return }
                        self?.channelHeard(config: config, text: text, final: final)
                    },
                    onError: { [weak self] error in
                        guard let self else { return }
                        Task { @MainActor in
                            guard self.captureGeneration == generation else { return }
                            await self.stop()
                            self.status = "\(config.name) stopped: \(error.localizedDescription)"
                        }
                    })

                let target = ChannelTarget(
                    id: config.id,
                    channel: config.channelIndex,
                    target: transcriber.format,
                    sink: transcriber.audioSink,
                    gainDB: config.gainDB
                )
                targets.append(target)
            }

            try capture.startMulti(device: device.id, targets: targets)
            running = true
            status = "Listening to \(targetConfigs.count) channel(s) on \(device.name)"
            if !skipped.isEmpty {
                status += ". Skipped \(skipped.map(\.name).joined(separator: ", ")): input not on this device"
            }
            startMeterTimer()
        } catch {
            capture.stop()
            stopMeterTimer()
            let toFinish = Array(activeTranscribers.values)
            activeTranscribers.removeAll()
            for t in toFinish {
                await t.finish()
            }
            running = false
            status = "Audio Error: \(error.localizedDescription)"
        }
    }

    func selectDevice(_ id: AudioDeviceID) {
        guard !busy, deviceID != id else { return }
        deviceID = id
        refreshDevices()
        if let uid = device?.uid, !uid.isEmpty {
            UserDefaults.standard.set(uid, forKey: Self.savedDeviceKey)
        }
        if running {
            busy = true
            Task {
                defer { busy = false }
                await stop()
                await start()
            }
        }
    }

    private func stop(discardPending: Bool = false) async {
        if discardPending { captureGeneration = UUID() }
        phraseCoach.reset()
        capture.stop()
        stopMeterTimer()
        for i in 0..<channelStates.count {
            channelStates[i].partial = ""
        }
        status = "Stopping…"
        let toFinish = Array(activeTranscribers.values)
        activeTranscribers.removeAll()
        for transcriber in toFinish {
            await transcriber.finish()
        }
        captureGeneration = UUID()
        running = false
        status = "Stopped"
    }

    private func channelHeard(config: ChannelConfig, text: String, final: Bool) {
        guard !sharing.isViewer else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if final {
            if !trimmed.isEmpty {
                let partialTime = channelStates.first(where: { $0.id == config.id })?.partialTime ?? Date()
                lines.append(Line(
                    time: partialTime,
                    text: trimmed,
                    channelID: config.id,
                    channelName: config.name,
                    channelColorHex: config.colorHex
                ))
                archiveOlderLines()
                hasUnsavedChanges = true

                // Check keyword rules against this channel's recognized text
                let matchedRules = keywordMatcher.match(text: trimmed, channelID: config.id, isFinal: true, excluding: phraseCoach.editing)
                for rule in matchedRules {
                    executeTrigger(rule: rule, channelName: config.name, channelIndex: config.channelIndex, lineID: lines.last?.id)
                }
            }
            if let idx = channelStates.firstIndex(where: { $0.id == config.id }) {
                channelStates[idx].partial = ""
            }
        } else {
            if let idx = channelStates.firstIndex(where: { $0.id == config.id }) {
                if channelStates[idx].partial.isEmpty {
                    channelStates[idx].partialTime = Date()
                }
                channelStates[idx].partial = trimmed
            }
        }
    }

    // MARK: - Keyword Rule & Trigger Execution

    public func executeTrigger(rule: KeywordRule, channelName: String? = nil, channelIndex: Int? = nil, lineID: UUID? = nil) {
        guard !sharing.isViewer else { return }
        var actionDesc = ""
        var sent = true

        // Dynamic MIDI channel routing: if followAudioChannel is true, route to MIDI channel matching audio input
        let resolveChannel: (UInt8) -> UInt8 = { defaultCh in
            if rule.followAudioChannel, let idx = channelIndex {
                return UInt8(idx % 16)
            }
            return defaultCh
        }

        switch rule.action {
        case .midiNoteOn(let ch, let note, let vel):
            let targetCh = resolveChannel(ch)
            sent = midiEngine.sendNoteOn(channel: targetCh, note: note, velocity: vel)
            actionDesc = "MIDI Note On (Ch:\(targetCh + 1) Note:\(note) Vel:\(vel))"

        case .midiNoteOff(let ch, let note, let vel):
            let targetCh = resolveChannel(ch)
            sent = midiEngine.sendNoteOff(channel: targetCh, note: note, velocity: vel)
            actionDesc = "MIDI Note Off (Ch:\(targetCh + 1) Note:\(note) Vel:\(vel))"

        case .midiCC(let ch, let ctrl, let val):
            let targetCh = resolveChannel(ch)
            sent = midiEngine.sendControlChange(channel: targetCh, controller: ctrl, value: val)
            actionDesc = "MIDI CC (Ch:\(targetCh + 1) CC:\(ctrl) Val:\(val))"

        case .midiProgramChange(let ch, let prog):
            let targetCh = resolveChannel(ch)
            sent = midiEngine.sendProgramChange(channel: targetCh, program: prog)
            actionDesc = "MIDI Program Change (Ch:\(targetCh + 1) Prog:\(prog))"

        case .midiMSC(let devID, let cmdFormat, let cmd, let cueNum, let cueList):
            sent = midiEngine.sendMSC(deviceID: devID, commandFormat: cmdFormat, command: cmd, cueNumber: cueNum, cueList: cueList)
            actionDesc = "MIDI Show Control (Dev:\(devID) Cue:\(cueNum ?? "-"))"

        case .wingLampFlash:
            sent = midiEngine.flashWINGLamp()
            actionDesc = "WING lamp: \(midiEngine.lampFlash.summary), then off"

        case .flashWindow:
            actionDesc = "Visual Alert"
            triggerFlashAlert()
        }

        let failure = sent ? nil : (midiEngine.lastError ?? "MIDI send failed")
        var item = TriggerLogItem(
            ruleKeyword: rule.keyword,
            description: failure.map { "NOT SENT (\($0)): \(actionDesc)" } ?? actionDesc,
            channelName: channelName
        )
        item.lineID = lineID
        triggerLogs.insert(item, at: 0)
        hasUnsavedChanges = true
        if triggerLogs.count > 100 {
            triggerLogs.removeLast()
        }

        let chLabel = channelName.map { "[\($0)] " } ?? ""
        if let failure {
            lastTriggerBanner = "\(chLabel)Heard '\(rule.keyword)' but nothing was sent: \(failure)"
            lastTriggerFailed = true
        } else {
            lastTriggerBanner = "\(chLabel)Fired rule '\(rule.keyword)': \(actionDesc)"
            lastTriggerFailed = false
        }
    }

    public func testRule(_ rule: KeywordRule) {
        executeTrigger(rule: rule, channelName: "Manual Test", channelIndex: 0)
    }

    private func triggerFlashAlert() {
        flashTrigger = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            self.flashTrigger = false
        }
    }

    // MARK: - Document Operations (Save / Save As / Open / Recent)

    private func loadRecentDocuments() {
        if let paths = UserDefaults.standard.stringArray(forKey: "LiveCueRecentDocumentPaths") {
            recentDocumentURLs = paths.compactMap { path in
                let url = URL(fileURLWithPath: path)
                return FileManager.default.fileExists(atPath: url.path) ? url : nil
            }
        }
    }

    private func addRecentDocument(_ url: URL) {
        var existing = recentDocumentURLs.filter { $0.path != url.path }
        existing.insert(url, at: 0)
        if existing.count > 10 {
            existing = Array(existing.prefix(10))
        }
        recentDocumentURLs = existing
        let paths = existing.map { $0.path }
        UserDefaults.standard.set(paths, forKey: "LiveCueRecentDocumentPaths")
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
    }

    public func clearRecentDocuments() {
        recentDocumentURLs.removeAll()
        UserDefaults.standard.removeObject(forKey: "LiveCueRecentDocumentPaths")
    }

    /// Offers to save unsaved work. Returns true when it's OK to go on
    /// (saved or discarded), false when the user cancelled.
    func confirmDiscardChanges(action: String) -> Bool {
        guard hasUnsavedChanges else { return true }
        let alert = NSAlert()
        alert.messageText = "Save changes to \(documentDisplayName)?"
        alert.informativeText = "The transcript and activity log will be lost if you \(action) without saving."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            save()
            return !hasUnsavedChanges
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    public func newSession() {
        guard canControlTranscript, confirmDiscardChanges(action: "start a new session") else { return }
        paused = false
        resetTranscript()
        for i in 0..<channelStates.count {
            channelStates[i].partial = ""
        }
        triggerLogs.removeAll()
        lastTriggerBanner = nil
        currentDocumentURL = nil
        sessionCreatedAt = Date()
        hasUnsavedChanges = false
        status = "New session started"
    }

    public func save() {
        if let url = currentDocumentURL {
            saveToURL(url)
        } else {
            saveAs()
        }
    }

    public func saveAs() {
        let savePanel = NSSavePanel()
        savePanel.canCreateDirectories = true
        let liveCueType = UTType(filenameExtension: "livecue") ?? .json
        savePanel.allowedContentTypes = [liveCueType, .json]

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm"
        let timestamp = formatter.string(from: Date())
        let defaultName = currentDocumentURL?.lastPathComponent ?? "LiveCue_Session_\(timestamp).livecue"
        savePanel.nameFieldStringValue = defaultName

        if savePanel.runModal() == .OK, let url = savePanel.url {
            saveToURL(url)
        }
    }

    private func saveToURL(_ url: URL) {
        do {
            let session = LiveCueSession(
                version: "1.0",
                title: url.deletingPathExtension().lastPathComponent,
                createdAt: sessionCreatedAt,
                modifiedAt: Date(),
                lines: try fullTranscript(),
                channels: channels,
                rules: keywordMatcher.rules,
                triggerLogs: triggerLogs,
                deviceName: device?.name
            )

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601

            let data = try encoder.encode(session)
            try data.write(to: url, options: .atomic)
            currentDocumentURL = url
            addRecentDocument(url)
            hasUnsavedChanges = false
            status = "Saved session to \(url.lastPathComponent)"
        } catch {
            status = "Failed to save session: \(error.localizedDescription)"
        }
    }

    public func openFile() {
        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = false
        openPanel.allowsMultipleSelection = false
        let liveCueType = UTType(filenameExtension: "livecue") ?? .json
        openPanel.allowedContentTypes = [liveCueType, .json]

        if openPanel.runModal() == .OK, let url = openPanel.url {
            openURL(url)
        }
    }

    public func openURL(_ url: URL) {
        guard canControlTranscript, confirmDiscardChanges(action: "open another session") else { return }
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let session = try decoder.decode(LiveCueSession.self, from: data)

            paused = false
            resetTranscript()
            lines = session.lines
            archiveOlderLines()
            if !session.channels.isEmpty {
                channels = Array(session.channels.prefix(AppConfig.maxChannelsLimit))
                syncChannelStates()
            }
            if !session.rules.isEmpty {
                keywordMatcher.rules = session.rules
            }
            triggerLogs = Array(session.triggerLogs.prefix(100))
            sessionCreatedAt = session.createdAt
            currentDocumentURL = url
            addRecentDocument(url)
            hasUnsavedChanges = false
            status = "Opened session '\(url.deletingPathExtension().lastPathComponent)' (\(session.lines.count) transcript lines)"
        } catch {
            status = "Failed to open session: \(error.localizedDescription)"
        }
    }

    func sharedLines(from offset: Int, limit: Int) throws -> [Line] {
        if offset >= archivedLineCount {
            return Array(lines.dropFirst(offset - archivedLineCount).prefix(limit))
        }
        return try transcriptArchive.page(from: offset, limit: limit) + Array(lines.prefix(max(0, limit - (archivedLineCount - offset))))
    }

    // MARK: - Export

    public func exportTranscript(format: ExportFormat) throws -> String {
        TranscriptExporter.export(lines: sharing.isViewer ? sharing.remoteLines : try fullTranscript(), format: format, defaultChannel: "Comms")
    }
}
