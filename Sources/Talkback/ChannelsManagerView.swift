import SwiftUI

struct ChannelsManagerView: View {
    var model: Model
    @State private var editing: ChannelConfig?

    private func save() {
        model.syncChannelStates()
        model.hasUnsavedChanges = true
        model.saveConfig()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Channels").font(.title3.bold())
                    Text(model.device?.name ?? "No audio device").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Add channel…") {
                    let unused = (0..<(model.device?.inputChannels ?? 1)).first { number in
                        !model.channels.contains { $0.channelIndex == number }
                    }
                    editing = ChannelConfig(name: "Comms Line", channelIndex: unused ?? 0)
                }.disabled(model.running || model.busy || model.channels.count >= model.maxChannelsLimit)
            }.padding(18)
            Divider()
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.channels) { channel in
                        channelRow(channel)
                        Divider()
                    }
                    if model.channels.isEmpty {
                        Button("Load default channels") {
                            model.channels = AppConfig.default.channels
                            save()
                        }.padding()
                    }
                    if model.running { Text("Stop listening to change channel assignments.").font(.caption).foregroundStyle(.secondary).padding() }
                }.padding(.horizontal, 18)
            }
        }
        .frame(minWidth: 640, minHeight: 350)
        .sheet(item: $editing) { channel in
            ChannelEditSheet(initialChannel: channel, maxChannels: model.device?.inputChannels ?? 16, onSave: { updated in
                guard !model.running, !model.busy else { return }
                if let i = model.channels.firstIndex(where: { $0.id == updated.id }) {
                    model.channels[i] = updated
                } else if model.channels.count < model.maxChannelsLimit {
                    model.channels.append(updated)
                }
                save()
                editing = nil
            }, onCancel: { editing = nil })
            .sessionStyle()
        }
    }

    private func channelRow(_ channel: ChannelConfig) -> some View {
        let state = model.channelStates.first { $0.id == channel.id }
        let locked = model.running || model.busy
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(channel.name).font(.headline).foregroundStyle(Color(hex: channel.colorHex) ?? .white)
                Text("Input \(channel.channelIndex + 1)").font(.caption).foregroundStyle(.secondary)
                ProgressView(value: Double(min(1, max(0, (20 * log10(max(0.0001, state?.level ?? 0)) + 60) / 60))))
                    .progressViewStyle(.linear).tint(.green).frame(width: 100)
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading) {
                GainControl(gainDB: channel.gainDB) { model.setGain($0, for: channel.id) }
                if model.running, let state, state.inputClipping() || state.clipping() {
                    Text(state.inputClipping() ? "Input clipping" : "Clipping after gain").font(.caption).foregroundStyle(.red)
                }
            }
            Button("Edit…") { editing = channel }.disabled(locked)
            Button(role: .destructive) {
                model.channels.removeAll { $0.id == channel.id }
                save()
            } label: { Image(systemName: "trash") }.disabled(locked).help("Remove channel")
            Toggle(channel.name, isOn: Binding(get: { channel.isEnabled }, set: { enabled in
                guard let i = model.channels.firstIndex(where: { $0.id == channel.id }) else { return }
                model.channels[i].isEnabled = enabled
                save()
            })).labelsHidden().tint(.green).controlSize(.small).disabled(locked)
        }.padding(.vertical, 15)
    }
}

struct ChannelEditSheet: View {
    var initialChannel: ChannelConfig?
    var maxChannels: Int
    var onSave: (ChannelConfig) -> Void
    var onCancel: () -> Void

    @State private var name: String = "Comms Line"
    @State private var channelIndex: Int = 0
    @State private var selectedColorHex: String = "#00E575"

    private let palette = [
        ("#00E575", "Mint"),
        ("#FF7640", "Orange"),
        ("#00D2FF", "Cyan"),
        ("#FFD600", "Yellow"),
        ("#FF2A85", "Pink"),
        ("#A259FF", "Purple"),
        ("#FF4D4D", "Coral"),
        ("#A4E804", "Lime"),
        ("#3498DB", "Blue"),
        ("#8E9297", "Slate")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Channel settings").font(.title3.bold())
            Divider()
            TextField("Name", text: $name)
            Picker("Audio input", selection: $channelIndex) {
                ForEach(0..<maxChannels, id: \.self) { Text("Input \($0 + 1)").tag($0) }
                if channelIndex >= maxChannels { Text("Input \(channelIndex + 1) unavailable").tag(channelIndex) }
            }
            HStack {
                Text("Color")
                ForEach(palette, id: \.0) { hex, label in
                    Button {
                        selectedColorHex = hex
                    } label: {
                        Circle().fill(Color(hex: hex) ?? .gray).frame(width: 21, height: 21)
                            .overlay { if selectedColorHex == hex { Image(systemName: "checkmark").foregroundStyle(.black) } }
                    }.buttonStyle(.plain).help(label).accessibilityLabel(label)
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                Button("Save channel") {
                    let ch = ChannelConfig(
                        id: initialChannel?.id ?? UUID(),
                        name: name.trimmingCharacters(in: .whitespaces),
                        colorHex: selectedColorHex,
                        channelIndex: channelIndex,
                        isEnabled: initialChannel?.isEnabled ?? true,
                        gainDB: initialChannel?.gainDB ?? 0
                    )
                    onSave(ch)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 430)
        .onAppear {
            if let initial = initialChannel {
                name = initial.name
                channelIndex = initial.channelIndex
                selectedColorHex = initial.colorHex
            }
        }
    }
}

// Helper extension for Color from hex
extension Color {
    init?(hex: String) {
        var hexSanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        hexSanitized = hexSanitized.replacingOccurrences(of: "#", with: "")

        var rgb: UInt64 = 0
        guard Scanner(string: hexSanitized).scanHexInt64(&rgb) else { return nil }

        let r = Double((rgb & 0xFF0000) >> 16) / 255.0
        let g = Double((rgb & 0x00FF00) >> 8) / 255.0
        let b = Double(rgb & 0x0000FF) / 255.0

        self.init(red: r, green: g, blue: b)
    }
}

// MARK: - Gain

/// A gain slider (−24…+24 dB) with a readout and a 0 dB reset.
struct GainControl: View {
    let gainDB: Double
    let onChange: (Double) -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text("Gain").foregroundStyle(.secondary)
            Slider(value: Binding(get: { gainDB }, set: { onChange($0) }), in: ChannelConfig.gainRange, step: 0.5)
                .frame(width: 120).accessibilityLabel("Gain")
            Text(Self.label(gainDB)).monospacedDigit().frame(width: 66, alignment: .trailing)
            Button("Reset") { onChange(0) }.controlSize(.small).disabled(gainDB == 0)
        }
    }

    static func label(_ dB: Double) -> String {
        if dB == 0 { return "0 dB" }
        let text = dB == dB.rounded() ? String(Int(dB)) : String(format: "%.1f", dB)
        return (dB > 0 ? "+" : "") + text + " dB"
    }
}
