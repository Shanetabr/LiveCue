import SwiftUI

struct ContentView: View {
    @Bindable var model: Model
    @AppStorage("LiveCueShowsRules") private var showsRules = true
    @Environment(\.openWindow) private var openWindow
    @State private var atLive = true

    private var link: SessionLink { model.sharing }
    private var states: [ChannelState] { link.isViewer ? link.remoteStates : model.channelStates }
    private var recent: [Line] { link.isViewer ? Array(link.remoteLines.suffix(600)) : model.lines }
    private var rules: [KeywordRule] { link.isViewer ? link.remoteInfo?.rules ?? [] : model.keywordMatcher.rules }
    private var paused: Bool { link.isViewer ? link.remotePaused : model.paused }
    private var listening: Bool { link.isViewer ? link.remoteListening : model.running }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 13) {
                Circle().fill(paused ? Color.orange : listening ? .green : .secondary).frame(width: 10, height: 10)
                Text(paused ? "Paused" : link.isViewer ? link.status : listening ? "Listening" : "Stopped").font(.headline).lineLimit(1)
                if !link.isViewer {
                    Button(listening || paused ? "Stop" : "Start") { model.toggle() }
                        .keyboardShortcut(.space, modifiers: []).disabled(model.busy)
                    Button(paused ? "Resume" : "Pause") { model.togglePause() }
                        .disabled(model.busy || (!listening && !paused))
                    Button("Clear…") { model.confirmClear() }.disabled(model.busy)
                }
                Spacer()
                ForEach(states.filter(\.isEnabled)) { state in ChannelMeter(state: state, listening: listening) }
                Button { showsRules.toggle() } label: { Image(systemName: "sidebar.right") }
                    .help(showsRules ? "Hide Rules" : "Show Rules").accessibilityLabel("Toggle Rules")
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
            if !link.isViewer && !listening && model.status != "Stopped" && model.status != "Paused" {
                HStack {
                    Text(model.status).font(.callout)
                    Spacer()
                    if model.isMicrophoneDenied { Button("Microphone Settings") { model.openMicrophonePrivacySettings() } }
                }.padding(.horizontal, 20).padding(.bottom, 8)
            }
            if !link.isViewer, let banner = model.lastTriggerBanner,
               model.lastTriggerFailed || model.triggerLogs.first?.lineID == nil {
                HStack {
                    Image(systemName: model.lastTriggerFailed ? "exclamationmark.triangle" : "bolt")
                    Text(banner).font(.callout)
                    Spacer()
                    Button { model.lastTriggerBanner = nil } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).accessibilityLabel("Dismiss cue notice")
                }.padding(.horizontal, 20).padding(.bottom, 8)
            }
            Divider()
            HStack(spacing: 0) {
                transcript.frame(maxWidth: .infinity, maxHeight: .infinity)
                if showsRules {
                    Divider()
                    sidebar.frame(width: 256)
                }
            }
        }
        .overlay { if model.flashTrigger && !link.isViewer { Rectangle().strokeBorder(Color.orange, lineWidth: 8).allowsHitTesting(false) } }
        .frame(minWidth: 750, minHeight: 390)
        .background(Color.sessionBackground)
        .preferredColorScheme(.dark)
        .navigationTitle(link.isViewer ? link.remoteInfo?.title ?? "Shared session" : model.documentDisplayName)
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 15) {
                    if recent.isEmpty && states.allSatisfy({ $0.partial.isEmpty }) {
                        Text(listening ? "Listening for speech…" : "No transcript yet").foregroundStyle(.secondary)
                    }
                    let events = link.isViewer ? link.remoteEvents : model.triggerLogs
                    ForEach(recent) { line in
                        row(line.time, line.channelName, line.channelColorHex, line.text)
                        ForEach(events.filter { $0.lineID == line.id }) { event in
                            Label(event.description, systemImage: "bolt").font(.caption)
                                .foregroundStyle(event.description.contains("NOT SENT") ? Color.orange : .green)
                                .padding(.leading, 75)
                        }
                    }
                    ForEach(states.filter { !$0.partial.isEmpty }) { state in
                        row(state.partialTime, state.name, state.colorHex, state.partial).italic().opacity(0.72)
                    }
                    Color.clear.frame(height: 1).id("live")
                }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }
            .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height - $0.contentOffset.y - $0.containerSize.height < 65 } action: { _, near in atLive = near }
            .onChange(of: recent.last?.id) { if atLive { proxy.scrollTo("live", anchor: .bottom) } }
            .overlay(alignment: .bottom) { if !atLive { Button("Jump to live") { proxy.scrollTo("live", anchor: .bottom) }.padding() } }
        }
    }

    private func row(_ date: Date, _ name: String?, _ hex: String?, _ words: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().second()))
                .monospacedDigit().font(.callout).foregroundStyle(.secondary)
            Text(name ?? "Comms").fontWeight(.semibold).foregroundStyle(hex.flatMap { Color(hex: $0) } ?? .secondary)
                .frame(width: 100, alignment: .leading)
            Text(words).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }.font(.body)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Rules").font(.headline)
                Spacer()
                if !link.isViewer { Button("Edit…") { openWindow(id: "rules") }.controlSize(.small) }
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if rules.isEmpty { Text("No cue rules").foregroundStyle(.secondary) }
                    ForEach(rules) { rule in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rule.keyword)
                                Text(rule.action.shortLabel).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle(rule.keyword, isOn: Binding(get: { rule.enabled }, set: { enabled in
                                guard !link.isViewer, let i = model.keywordMatcher.rules.firstIndex(where: { $0.id == rule.id }) else { return }
                                model.keywordMatcher.rules[i].enabled = enabled
                                model.hasUnsavedChanges = true
                                model.saveConfig()
                            })).labelsHidden().toggleStyle(.switch).tint(.green).controlSize(.mini).disabled(link.isViewer)
                        }
                        Divider()
                    }
                }
            }
        }.padding(16)
    }
}

private struct ChannelMeter: View {
    var state: ChannelState
    var listening: Bool
    private var shortName: String {
        let words = state.name.split(separator: " ")
        if state.name.count <= 7 { return state.name }
        if let first = words.first, words.count > 1, first.count <= 6 { return String(first) }
        if words.count > 1 { return words.compactMap { $0.first.map(String.init) }.joined() }
        return String(state.name.prefix(6))
    }

    var body: some View {
        let db = 20 * log10(max(0.000001, listening ? state.level : 0))
        VStack(spacing: 3) {
            VStack(spacing: 1) {
                ForEach([-3, -12, -20, -30, -40, -55], id: \.self) { threshold in
                    Capsule().fill(db >= Float(threshold) ? (threshold == -3 ? Color.red : threshold == -12 ? .orange : .green) : Color.white.opacity(0.12))
                        .frame(width: 6, height: 4)
                }
            }
            Text(shortName).font(.caption2).lineLimit(1).truncationMode(.tail)
        }.frame(width: 46).help("\(state.name) · Input \(state.channelIndex + 1) · \(Int(db)) dBFS")
        .accessibilityElement(children: .ignore).accessibilityLabel(state.name).accessibilityValue("\(Int(db)) decibels")
    }
}

private extension TriggerAction {
    var shortLabel: String {
        switch self {
        case .wingLampFlash: "Flash WING lamp"
        case .flashWindow: "Visual alert"
        case .midiNoteOn(_, let note, _): "Note on · \(note)"
        case .midiNoteOff(_, let note, _): "Note off · \(note)"
        case .midiCC(_, let controller, let value): "CC \(controller) · \(value)"
        case .midiProgramChange(_, let program): "Program \(program)"
        case .midiMSC: "MIDI Show Control"
        }
    }
}


extension Color {
    static let sessionBackground = Color(red: 0.125, green: 0.128, blue: 0.14)
}

extension View {
    func sessionStyle() -> some View {
        self.background(Color.sessionBackground)
            .preferredColorScheme(.dark)
            .toggleStyle(.switch)
    }
}
