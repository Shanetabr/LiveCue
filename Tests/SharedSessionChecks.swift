import Foundation

// Build with scripts/test-sharing.sh. Use --network to also exercise local
// Bonjour discovery and encrypted MultipeerConnectivity links.
@main struct SharedSessionChecks {
    @MainActor static func main() async throws {
        setbuf(stdout, nil)
        let master = Model()
        let viewer = Model()
        master.sharing.diagnostics = { print("Master:", $0) }
        viewer.sharing.diagnostics = { print("Viewer:", $0) }
        master.midiEngine.heartbeatEnabled = false
        viewer.midiEngine.heartbeatEnabled = false
        master.sharing.deviceName = "LiveCue QA master " + UUID().uuidString.prefix(6)
        viewer.sharing.deviceName = "LiveCue QA viewer"
        let previousName = UserDefaults.standard.object(forKey: "LiveCuePeerName")
        defer { UserDefaults.standard.set(previousName, forKey: "LiveCuePeerName") }
        let source = (0..<1300).map { Line(text: "Cue \($0)") }
        let rule = KeywordRule(keyword: "Check", action: .flashWindow)
        let fixture = LiveCueSession(lines: source, channels: [ChannelConfig(name: "QA comms")], rules: [rule])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".livecue")
        defer { try? FileManager.default.removeItem(at: url) }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(fixture).write(to: url)
        master.openURL(url)
        precondition(master.archivedLineCount > 0)
        var cursor = SessionCursor(epoch: nil, offset: 0, metadata: nil)
        repeat {
            let page = try master.sharing.makePage(for: cursor, model: master)
            let received = try JSONDecoder().decode(SessionPage.self, from: JSONEncoder().encode(page))
            precondition(viewer.sharing.apply(received))
            cursor = SessionCursor(epoch: page.epoch, offset: viewer.sharing.remoteLines.count, metadata: page.metadata)
        } while cursor.offset < source.count
        precondition(viewer.sharing.remoteLines.map(\.id) == source.map(\.id))
        precondition(viewer.sharing.remoteInfo?.channels.first?.name == "QA comms")
        precondition(viewer.sharing.remoteInfo?.rules == [rule] && viewer.triggerLogs.isEmpty)
        let idle = try master.sharing.makePage(for: cursor, model: master)
        precondition(idle.info == nil && idle.lines.isEmpty)
        master.running = true
        master.togglePause()
        try await waitFor("pause") { master.paused && !master.busy }
        let paused = try master.sharing.makePage(for: cursor, model: master)
        precondition(viewer.sharing.apply(paused) && viewer.sharing.remotePaused)
        precondition(master.transcriptLineCount == source.count && !master.running)
        master.triggerLogs = [TriggerLogItem(ruleKeyword: "Check", description: "Test")]
        master.clear()
        precondition(master.triggerLogs.count == 1 && master.keywordMatcher.rules == [rule])
        precondition(!master.paused && !master.running && master.transcriptLineCount == 0)
        master.keywordMatcher.rules = []
        let reset = try master.sharing.makePage(for: cursor, model: master)
        precondition(viewer.sharing.apply(reset) && !viewer.sharing.remotePaused && viewer.sharing.remoteLines.isEmpty && viewer.sharing.remoteInfo?.rules == [])
        print("PASS: archived and recent transcript, metadata, empty rule lists, incremental transfer and resets")
        let args = CommandLine.arguments
        if args.count == 3 {
            try await network(role: args[1], directory: URL(fileURLWithPath: args[2]), model: master)
        }
    }

    @MainActor static func waitFor(_ detail: String, _ ready: () -> Bool) async throws {
        for _ in 0..<180 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(250))
        }
        throw Failure("Timed out: " + detail)
    }

    @MainActor static func network(role: String, directory: URL, model: Model) async throws {
        let link = model.sharing
        let marker = directory.appendingPathComponent("invitation")
        let name = "QA master " + directory.lastPathComponent.suffix(10)
        defer { link.leave() }
        if role == "master" {
            link.deviceName = name
            link.startMaster()
            try Data(link.code.utf8).write(to: marker, options: .atomic)
            try await waitFor("two joined Macs") { link.participants.count == 2 }
            model.channels[0].name = "Stage manager"
            model.syncChannelStates()
            model.keywordMatcher.rules = [KeywordRule(keyword: "Shared cue", action: .flashWindow)]
            model.lines.append(Line(text: "Second live cue"))
            try await waitFor("viewer acknowledgments") {
                ["first", "second"].allSatisfy { FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path) }
            }
            print("PASS: two encrypted peer sessions active")
        } else {
            try await waitFor("master startup") { FileManager.default.fileExists(atPath: marker.path) }
            link.deviceName = role
            link.browse()
            precondition(!model.canControlTranscript)
            model.togglePause()
            model.clear()
            precondition(!model.busy && !model.paused)
            try await waitFor("discovery") { link.hosts.contains { $0.displayName == name } }
            guard let host = link.hosts.first(where: { $0.displayName == name }) else { throw Failure("Master disappeared") }
            link.joinCode = try String(contentsOf: marker, encoding: .utf8)
            link.join(host)
            try await waitFor("master edits") {
                link.remoteLines.last?.text == "Second live cue" && link.remoteInfo?.participants.sorted() == ["first", "second"] &&
                link.remoteInfo?.channels.first?.name == "Stage manager" && link.remoteInfo?.rules.first?.keyword == "Shared cue"
            }
            try Data().write(to: directory.appendingPathComponent(role))
            try await waitFor("master disconnect") { link.status.hasPrefix("Disconnected") }
            precondition(link.remoteLines.last?.text == "Second live cue")
            print("PASS: " + role + " received the roster, channel name, rule and transcript, then retained history on disconnect")
        }
    }

    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }
}
