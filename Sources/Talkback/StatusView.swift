import SwiftUI

private let mint = Color(red: 0.0, green: 0.90, blue: 0.46)
private let amber = Color(red: 1.0, green: 0.65, blue: 0.10)
private let red = Color(red: 1.0, green: 0.25, blue: 0.25)
private let grey = Color(white: 0.45)

/// The "LiveCue Status" window: what's working right now, plus Test Connection.
struct StatusView: View {
    var model: Model
    private var test: ConnectionTest { model.connectionTest }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    liveStatus(now: context.date)
                }
                testSection
            }
            .padding(18)
        }
        .frame(minWidth: 520, minHeight: 560)
        .preferredColorScheme(.dark)
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Text("Connection status").font(.title3.bold())
            Spacer()
            Button(test.isRunning ? "Testing…" : "Test connection") { test.run() }
            .disabled(test.isRunning)
        }
    }

    // MARK: Live status

    private func liveStatus(now: Date) -> some View {
        let midi = model.midiEngine
        return VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Current status")
            row(model.running ? mint : grey, "Listening",
                model.paused ? "Paused" : model.running ? model.status : "Stopped")
            if model.running {
                row(mint, "Audio input", model.audioInputStatus)
            }
            if !model.channelsMissingOnDevice.isEmpty {
                row(amber, "Channels", "\(model.channelsMissingOnDevice.map(\.name).joined(separator: ", ")) use an input this device doesn't have and will be skipped.")
            }
            if midi.selectedUSBOutput != 0 {
                let ok = midi.usbOutputs.contains { $0.id == midi.selectedUSBOutput }
                row(ok ? mint : red, "WING (USB)", ok ? "Sending straight to the WING over USB." : "The WING USB port isn't connected.")
            } else {
                let session = midi.networkOutputs.first { $0.id == midi.selectedNetworkOutputID }
                row(session != nil ? mint : red, "Network MIDI",
                    session.map { "Sending on \($0.name)." } ?? "No network session. Set one up in Audio MIDI Setup.")
                let others = midi.otherHostNames
                row(others.isEmpty ? amber : mint, "Macs on the network",
                    others.isEmpty ? "No other Mac is advertising network MIDI. Check the Ethernet cable and that the audio MacBook is on."
                                   : others.joined(separator: ", "))
                bridgeRow(now: now)
            }
            if let lamp = midi.lastLampCommand {
                row(grey, "Last lamp message", "\(lamp.value == 0 ? "OFF" : "ON") sent \(ago(lamp.at, now))")
            }
            if let banner = model.lastTriggerBanner {
                row(model.lastTriggerFailed ? red : mint, "Last rule", banner)
            }
            if let error = midi.lastError {
                row(amber, "Last problem", error)
            }
        }

    }

    @ViewBuilder
    private func bridgeRow(now: Date) -> some View {
        let midi = model.midiEngine
        if let reply = midi.lastBridgeReply, now.timeIntervalSince(reply.at) < 25 {
            row(mint, "Audio MacBook bridge", "Online. Bridge Connector \(reply.version), answered \(ago(reply.at, now)) in \(reply.roundTripMs) ms.")
            row(reply.wingFound ? mint : red, "WING", reply.wingFound ? "Plugged into the audio MacBook (WING Port 4)." : "The bridge can't see WING Port 4. Check the USB cable and that the WING is on.")
        } else if let reply = midi.lastBridgeReply {
            row(red, "Audio MacBook bridge", "Not answering. Last answer \(ago(reply.at, now)). Check the cable and that the audio MacBook is on.")
        } else {
            row(amber, "Audio MacBook bridge", midi.bridgePingsSent == 0
                ? "Checking…"
                : "Hasn't answered. On the Mac connected to the WING, open LiveCue and turn on MIDI Bridge in the menu bar.")
        }
    }

    // MARK: Test Connection

    private var testSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("Connection test")
            Text(test.summary)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12).padding(.bottom, 8)
            ForEach(test.steps) { step in
                stepRow(step)
            }
            HStack {
                Button("Bridge setup instructions") {
                    test.perform(.bridgeSetup)
                }
                Spacer()
            }
            .padding(12)
            if let message = test.bridgeInstructions {
                Text(message).font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 12).padding(.bottom, 12)
            }
        }

    }

    private func stepRow(_ step: ConnectionTest.Step) -> some View {
        HStack(alignment: .top, spacing: 10) {
            icon(step.state).frame(width: 18)
            VStack(alignment: .leading, spacing: 4) {
                Text(step.title).font(.system(size: 13, weight: .bold))
                if !step.detail.isEmpty {
                    Text(step.detail).font(.system(size: 12)).foregroundStyle(Color(white: 0.75))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if step.state == .needsAnswer {
                    HStack {
                        Button("Yes, it flashed") { test.answerLamp(flashed: true) }
                        Button("No flash") { test.answerLamp(flashed: false) }
                    }
                }
                if let fix = step.fix {
                    Button(fix == .openAudioMIDISetup ? "Open Audio MIDI Setup" : "Show bridge setup") {
                        test.perform(fix)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    @ViewBuilder
    private func icon(_ state: ConnectionTest.State) -> some View {
        switch state {
        case .waiting: Image(systemName: "circle").foregroundStyle(grey)
        case .running: ProgressView().controlSize(.small)
        case .passed: Image(systemName: "checkmark.circle.fill").foregroundStyle(mint)
        case .warning: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(amber)
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(red)
        case .skipped: Image(systemName: "minus.circle").foregroundStyle(grey)
        case .needsAnswer: Image(systemName: "questionmark.circle.fill").foregroundStyle(amber)
        }
    }

    // MARK: Helpers

    @ViewBuilder private func sectionTitle(_ text: String) -> some View {
        Divider()
        Text(text)
            .font(.headline)
            .foregroundStyle(Color(white: 0.6))
            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 6)
    }

    private func row(_ color: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(color).frame(width: 9, height: 9).padding(.top, 4)
            Text(title).font(.system(size: 12, weight: .bold)).frame(width: 150, alignment: .leading)
            Text(detail).font(.system(size: 12)).foregroundStyle(Color(white: 0.8))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    private func ago(_ date: Date, _ now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(date)))
        if s < 2 { return "just now" }
        if s < 60 { return "\(s) s ago" }
        if s < 3600 { return "\(s / 60) min ago" }
        return "at \(date.formatted(date: .omitted, time: .shortened))"
    }
}
