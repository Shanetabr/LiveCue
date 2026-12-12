import SwiftUI
import CoreMIDI
import AppKit

struct MIDISettingsView: View {
    var model: Model
    @State private var testChannel: Int = 1
    @State private var showAdvanced = false

    private var midi: MIDIEngine { model.midiEngine }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    sendToCard
                    lampCard
                    if let err = midi.lastError {
                        errorBanner(err)
                    }
                    advancedSection
                }
                .padding(16)
            }
        }
        .frame(minWidth: 560, minHeight: 420)
    }

    private var header: some View {
        HStack {
            Text("MIDI settings").font(.title3.bold())
            Spacer()
            OpenStatusButton(model: model, runTest: true, title: "Test connection")
            Button("Audio MIDI Setup…") {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Audio MIDI Setup.app"))
            }
        }.padding(18)
    }

    // MARK: Send to

    private var sendToCard: some View {
        card("Output") {
            Picker("Send to", selection: Bindable(midi).selectedUSBOutput) {
                Text("Network MIDI session (audio Mac and bridge)").tag(MIDIEndpointRef(0))
                ForEach(midi.usbOutputs) { output in
                    Text("\(output.name) (USB, this Mac)").tag(output.id)
                }
                if midi.selectedUSBOutput != 0, !midi.usbOutputs.contains(where: { $0.id == midi.selectedUSBOutput }) {
                    Text("Selected WING USB port unavailable").tag(midi.selectedUSBOutput)
                }
            }
            if midi.selectedUSBOutput == 0 {
                HStack {
                    Picker("Network session", selection: Bindable(midi).selectedNetworkOutputID) {
                        Text("Choose a network session").tag(Optional<MIDIUniqueID>.none)
                        ForEach(midi.networkOutputs) { output in
                            Text(output.name).tag(Optional(output.id))
                        }
                        if let id = midi.selectedNetworkOutputID, !midi.networkOutputs.contains(where: { $0.id == id }) {
                            Text("Selected session unavailable").tag(Optional(id))
                        }
                    }
                    Button("Refresh") { midi.refreshMIDIPorts() }
                }
                TimelineView(.periodic(from: .now, by: 2)) { _ in
                    statusLine(
                        ok: midi.bridgeOnline,
                        okText: "Bridge on the audio Mac is online\(midi.lastBridgeReply.map { $0.wingFound ? " and sees the WING" : ", but can't see the WING" } ?? "").",
                        badText: midi.networkPortAvailable
                            ? "The audio Mac's bridge isn't answering. Press Test connection to find out why."
                            : "No network session. Turn one on in Audio MIDI Setup and connect the audio Mac."
                    )
                }
            } else {
                let ok = midi.usbOutputs.contains { $0.id == midi.selectedUSBOutput }
                statusLine(ok: ok, okText: "Sending straight to the WING over USB.",
                           badText: "The WING USB port isn't connected. Check the cable and that the WING is on.")
            }
        }
    }

    // MARK: WING lamp

    private var lampCard: some View {
        let flash = Bindable(midi).lampFlash
        return card("WING lamp") {
            HStack(spacing: 8) {
                Button(midi.isLampFlashing ? "Flashing…" : "Flash") { midi.flashWINGLamp() }
                Button("On") { midi.setWINGLamp(on: true) }
                Button("Off") { midi.setWINGLamp(on: false) }
                Spacer()
                Text("Last sent: \(midi.lastSentMIDI)")
                    .font(.callout).monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Divider()

            HStack {
                Text("Flash pattern").font(.system(size: 13, weight: .bold))
                Spacer()
                Text(midi.lampFlash.presetName ?? "Custom")
                    .font(.callout).monospacedDigit()
                    .foregroundStyle(Color.orange)
            }
            HStack(spacing: 6) {
                ForEach(LampFlashSettings.presets) { preset in
                    let selected = midi.lampFlash.presetName == preset.name
                    Button(preset.name) {
                        var next = preset.settings
                        next.brightness = midi.lampFlash.brightness
                        midi.lampFlash = next
                    }
                    .disabled(selected)
                }
            }

            sliderRow("Light on", value: flash.onSeconds, range: 0.1...5, step: 0.05,
                      label: LampFlashSettings.fmt(midi.lampFlash.onSeconds))
            sliderRow("Light off between", value: flash.offSeconds, range: 0.1...5, step: 0.05,
                      label: LampFlashSettings.fmt(midi.lampFlash.offSeconds))
                .disabled(midi.lampFlash.flashes == 1)
                .opacity(midi.lampFlash.flashes == 1 ? 0.45 : 1)
            HStack {
                Text("Flashes").frame(width: 130, alignment: .leading)
                Stepper(value: flash.flashes, in: 1...20) {
                    Text("\(midi.lampFlash.flashes)").font(.callout).monospacedDigit()
                }
                Spacer()
            }
            sliderRow("Brightness", value: Binding(
                get: { Double(midi.lampFlash.brightness) },
                set: { midi.lampFlash.brightness = Int($0.rounded()) }),
                range: 1...127, step: 1,
                label: "\(Int((Double(midi.lampFlash.brightness) / 127 * 100).rounded()))%")

            FlashPatternPreview(settings: midi.lampFlash)
                .frame(height: 26)
            HStack {
                Text(midi.lampFlash.summary + ", then off.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(white: 0.75))
                Spacer()
                Button("Reset") { midi.lampFlash = .default }
                    .disabled(midi.lampFlash == .default)
            }
            Text("Saved automatically. Used by the Front of House rule, the Flash button and Test Connection. The lamp always ends off.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onChange(of: midi.lampFlash) { _, _ in model.saveConfig() }
    }

    // MARK: Advanced

    private var advancedSection: some View {
        DisclosureGroup(isExpanded: $showAdvanced) {
            VStack(alignment: .leading, spacing: 14) {
                card("Receiving") {
                    Picker("Network receive port", selection: Bindable(midi).selectedNetworkInputID) {
                        Text("Choose a network port").tag(Optional<MIDIUniqueID>.none)
                        ForEach(midi.networkInputs) { input in
                            Text(input.name).tag(Optional(input.id))
                        }
                        if let id = midi.selectedNetworkInputID, !midi.networkInputs.contains(where: { $0.id == id }) {
                            Text("Selected network port unavailable").tag(Optional(id))
                        }
                    }
                    Text("LiveCue hears the bridge's answers here. It normally matches the session you send on.")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Received: \(midi.receivedNetworkMessages) • Forwarded to USB: \(midi.forwardedMessages) • Sent: \(midi.sentMessageCount)")
                        .font(.callout).monospacedDigit()
                    Text("Last received: \(midi.lastReceivedMIDI)")
                        .font(.callout).monospacedDigit()
                }

                card("Macs on the network") {
                    if midi.advertisedHostNames.isEmpty {
                        Text("No network MIDI sessions seen yet.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    } else {
                        ForEach(midi.advertisedHostNames, id: \.self) { name in
                            HStack(spacing: 8) {
                                Image(systemName: "desktopcomputer").foregroundStyle(Color.green)
                                Text(name).font(.system(size: 12, weight: .semibold))
                                if name == MIDIEngine.thisMacName {
                                    Text("this Mac").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    Text("Being seen doesn't mean connected. Connect Macs in Audio MIDI Setup → Network.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                card("MIDI test") {
                    HStack(spacing: 10) {
                        Button("Note On (C4)") { midi.sendNoteOn(channel: UInt8(testChannel - 1), note: 60, velocity: 127) }
                        Button("Note Off (C4)") { midi.sendNoteOff(channel: UInt8(testChannel - 1), note: 60, velocity: 0) }
                        Button("MSC GO cue 1") { midi.sendMSC(deviceID: 1, commandFormat: 0x01, command: 0x01, cueNumber: "1") }
                        Spacer()
                    }
                    Text("Sends to the output chosen in Send to. Bridge Connector ignores these; they're for QLab or a lighting desk.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 10)
        } label: {
            Text("Advanced")
                .font(.callout).monospacedDigit()
                .foregroundStyle(Color(white: 0.6))
        }
    }

    // MARK: Pieces

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content()
            Divider().padding(.top, 6)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statusLine(ok: Bool, okText: String, badText: String) -> some View {
        HStack(spacing: 8) {
            Circle().fill(ok ? Color.green : Color.orange).frame(width: 8, height: 8)
            Text(ok ? okText : badText)
                .font(.system(size: 12))
                .foregroundStyle(ok ? Color.green : Color.orange)
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, label: String) -> some View {
        HStack {
            Text(title).frame(width: 130, alignment: .leading)
            Slider(value: value, in: range, step: step)
            Text(label)
                .font(.callout).monospacedDigit()
                .frame(width: 60, alignment: .trailing)
        }
    }

    private func errorBanner(_ err: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.orange)
            Text(err).font(.callout).monospacedDigit().foregroundStyle(Color.orange)
            Spacer()
        }
        .padding(10)
        .background(Color.orange.opacity(0.12))
        .cornerRadius(6)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.orange.opacity(0.3), lineWidth: 1))
    }
}

/// A strip showing when the lamp is on (amber, by brightness) across the pattern.
struct FlashPatternPreview: View {
    let settings: LampFlashSettings

    var body: some View {
        let s = settings.clamped
        let total = max(s.schedule.last?.time ?? 1, 0.1)
        Canvas { context, size in
            let back = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 4)
            context.fill(back, with: .color(Color(white: 0.13)))
            let schedule = s.schedule
            let alpha = 0.35 + 0.65 * Double(s.brightness) / 127
            for i in stride(from: 0, to: schedule.count - 1, by: 2) {
                let x0 = schedule[i].time / total * size.width
                let x1 = schedule[i + 1].time / total * size.width
                let rect = CGRect(x: x0, y: 3, width: max(2, x1 - x0), height: size.height - 6)
                context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(Color.orange.opacity(alpha)))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Text(LampFlashSettings.fmt(total))
                .font(.callout).monospacedDigit()
                .foregroundStyle(Color(white: 0.6))
                .padding(.trailing, 4).padding(.bottom, 1)
        }
        .accessibilityLabel("Flash pattern: \(settings.summary)")
    }
}
