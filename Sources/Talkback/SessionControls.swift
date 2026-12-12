import CoreMIDI
import SwiftUI

struct PreferencesView: View {
    var model: Model
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Form {
            if model.sharing.isViewer, let info = model.sharing.remoteInfo {
                Section("Master audio input") {
                    LabeledContent("Device", value: info.audioDevice ?? "Unavailable")
                    ForEach(info.channels) { channel in LabeledContent("Input \(channel.channelIndex + 1)", value: channel.name) }
                }
            } else {
                Section("Audio input") {
                    Picker("Device", selection: Binding(get: { model.deviceID }, set: { model.selectDevice($0) })) {
                        if model.devices.isEmpty { Text("No input devices").tag(UInt32(0)) }
                        ForEach(model.devices) { device in Text(device.name).tag(device.id) }
                    }.disabled(model.busy)
                    if let device = model.device { LabeledContent("Format", value: device.channelSummary) }
                    HStack {
                        Button("Configure channels…") { openWindow(id: "channels") }
                        Button("Rescan devices") { model.refreshDevices() }
                    }
                    Text(model.audioInputStatus).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("MIDI") {
                BridgeRouting(engine: model.midiEngine)
                Button("Cue outputs and lamp settings…") { openWindow(id: "midi") }
            }
            Section("Shared session") { Button("Manage sharing…") { openWindow(id: "sharing") } }
        }.formStyle(.grouped).scrollContentBackground(.hidden).frame(width: 490)
    }
}

struct BridgeRouting: View {
    @Bindable var engine: MIDIEngine
    var body: some View {
        Picker("RTP-MIDI session", selection: $engine.selectedNetworkOutputID) {
            Text("Choose a session").tag(MIDIUniqueID?.none)
            ForEach(engine.networkOutputs) { Text($0.name).tag(Optional($0.id)) }
            if let id = engine.selectedNetworkOutputID, !engine.networkOutputs.contains(where: { $0.id == id }) {
                Text("Session unavailable").tag(Optional(id))
            }
        }
        Picker("WING USB port", selection: $engine.bridgeWingID) {
            Text("Choose a port").tag(MIDIUniqueID?.none)
            ForEach(engine.bridgeWings) { Text($0.name).tag(Optional($0.id)) }
            if let id = engine.bridgeWingID, !engine.bridgeWings.contains(where: { $0.id == id }) {
                Text("Port unavailable").tag(Optional(id))
            }
        }
    }
}

struct BridgePanel: View {
    @Bindable var engine: MIDIEngine
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("MIDI Bridge", isOn: $engine.bridgeEnabled).toggleStyle(.switch).tint(.green)
            Divider()
            Text(engine.bridgeStatus).font(.callout)
            if engine.bridgeEnabled {
                LabeledContent("To WING", value: "\(engine.forwardedMessages)")
                LabeledContent("From WING", value: "\(engine.returnedMessages)")
            }
            Divider()
            HStack {
                Button("Open LiveCue") { NSApp.activate(ignoringOtherApps: true); openWindow(id: "session") }
                Button("Preferences…") { NSApp.activate(ignoringOtherApps: true); openSettings() }
            }
        }.monospacedDigit().padding(16).frame(width: 310)
    }
}

struct SharingView: View {
    var model: Model
    var body: some View {
        @Bindable var link = model.sharing
        Form {
            Section("This Mac") {
                TextField("Device name", text: $link.deviceName).disabled(link.role != .local)
                Text(link.status).foregroundStyle(.secondary)
            }
            switch link.role {
            case .local:
                Section {
                    Button("Host as master") { link.startMaster() }
                    Button("Find a shared session") { link.browse() }.disabled(model.running || model.busy)
                    Text(model.running ? "Stop listening here before joining another Mac." : "The master manages rules, captures audio and fires cues. Other Macs follow the session.")
                        .font(.caption)
                }
            case .master:
                Section("Join from another Mac") {
                    LabeledContent("Session code") { Text(link.code).monospacedDigit().textSelection(.enabled) }
                    ForEach(Array(link.participants.enumerated()), id: \.offset) { _, name in Label(name, systemImage: "desktopcomputer") }
                    Button("Stop sharing") { link.leave() }
                }
            case .viewer:
                Section("Master Macs") {
                    TextField("Session code", text: $link.joinCode)
                    if link.hosts.isEmpty { Text("Searching the local network…").foregroundStyle(.secondary) }
                    ForEach(link.hosts, id: \.self) { host in
                        Button("Join " + host.displayName) { link.join(host) }.disabled(link.joinCode.count != 8)
                    }
                }
                if let info = link.remoteInfo {
                    Section("Shared devices") {
                        LabeledContent("Master", value: info.master)
                        LabeledContent("Audio input", value: info.audioDevice ?? "Unavailable")
                        ForEach(Array(info.participants.enumerated()), id: \.offset) { _, name in Text(name) }
                    }
                }
                Button("Leave shared session") { link.leave() }
            }
        }.formStyle(.grouped).scrollContentBackground(.hidden).frame(minWidth: 420, minHeight: 390)
    }
}
