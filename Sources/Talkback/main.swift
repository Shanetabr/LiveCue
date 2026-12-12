import AVFoundation
import SwiftUI

struct LiveCueApp: App {
    @State private var model = Model()
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("LiveCue", id: "session") {
            ContentView(model: model)
                .onOpenURL { url in
                    model.openURL(url)
                }
                .onAppear { appDelegate.model = model }
        }
        .defaultSize(width: 1060, height: 590)
        .commands {
            CommandMenu("Session") {
                Button("Shared Session…") { openWindow(id: "sharing") }
                Button("Edit Cue Rules…") { openWindow(id: "rules") }.disabled(model.sharing.isViewer)
                Button("Activity Log…") { openWindow(id: "log") }
                Divider()
                Button("Export Transcript…") { openWindow(id: "export") }
                Button("Clear Transcript…") { model.confirmClear() }
                    .disabled(!model.canControlTranscript)
            }
            CommandMenu("Connection") {
                OpenStatusButton(model: model, runTest: true, title: "Test Connection")
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                OpenStatusButton(model: model, title: "Status Window")
                    .keyboardShortcut("i", modifiers: [.command])

            }
            CommandGroup(replacing: .newItem) {
                Button("New Session") {
                    model.newSession()
                }
                .keyboardShortcut("n", modifiers: .command).disabled(model.sharing.isViewer)

                Button("Open…") {
                    model.openFile()
                }
                .keyboardShortcut("o", modifiers: .command).disabled(model.sharing.isViewer)

                Menu("Open Recent") {
                    if model.recentDocumentURLs.isEmpty {
                        Text("No Recent Sessions")
                    } else {
                        ForEach(model.recentDocumentURLs, id: \.self) { url in
                            Button(url.deletingPathExtension().lastPathComponent) {
                                model.openURL(url)
                            }
                        }
                        Divider()
                        Button("Clear Menu") {
                            model.clearRecentDocuments()
                        }
                    }
                }
            }

            CommandGroup(replacing: .saveItem) {
                Button("Save") {
                    model.save()
                }
                .keyboardShortcut("s", modifiers: .command).disabled(model.sharing.isViewer)

                Button("Save As…") {
                    model.saveAs()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift]).disabled(model.sharing.isViewer)
            }
        }

        Settings { PreferencesView(model: model).sessionStyle() }
        MenuBarExtra("LiveCue MIDI Bridge", systemImage: "arrow.left.arrow.right") {
            BridgePanel(engine: model.midiEngine).sessionStyle()
        }.menuBarExtraStyle(.window)
        Window("Cue Rules", id: "rules") { KeywordRulesView(model: model).disabled(model.sharing.isViewer).sessionStyle() }
        Window("Channels", id: "channels") { ChannelsManagerView(model: model).disabled(model.sharing.isViewer).sessionStyle() }
        Window("MIDI Settings", id: "midi") { MIDISettingsView(model: model).sessionStyle() }
        Window("Activity Log", id: "log") { TriggerLogView(model: model).sessionStyle() }
        Window("Shared Session", id: "sharing") { SharingView(model: model).sessionStyle() }
        Window("Export Transcript", id: "export") { ExportWindow(model: model) }
        Window("LiveCue Status", id: "status") {
            StatusView(model: model).sessionStyle()
        }
        .defaultSize(width: 600, height: 680)
    }
}

/// `LiveCue --file speech.wav [channel]` runs a sound file through the same
/// path as the live input and prints what was heard. No microphone, no window.
@MainActor
func checkFile(_ path: String, channel: Int) async -> Int32 {
    do {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
        let transcriber = try await Transcriber.make { print($0) }
        let feeder = ChannelFeeder(channel: channel, target: transcriber.format)
        try await transcriber.start(
            onResult: { text, final in print(final ? "final:   \(text)" : "partial: \(text)") },
            onError: { print("error: \($0.localizedDescription)") })
        while file.framePosition < file.length {
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096) else { break }
            try file.read(into: buffer)
            if let out = feeder.feed(buffer) { try await transcriber.send(out) }
        }
        await transcriber.finish()
        return 0
    } catch {
        print("error: \(error.localizedDescription)")
        return 1
    }
}

let arguments = CommandLine.arguments
if let flag = arguments.firstIndex(of: "--file"), arguments.count > flag + 1 {
    let channel = arguments.count > flag + 2 ? max(0, (Int(arguments[flag + 2]) ?? 1) - 1) : 0
    Task {
        exit(await checkFile(arguments[flag + 1], channel: channel))
    }
    dispatchMain()
} else {
    LiveCueApp.main()
}
