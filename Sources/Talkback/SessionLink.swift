// Encrypted local Mac-to-Mac replication. Each viewer has a separate MCSession
// with the master, so viewers cannot supply state to one another.
@preconcurrency import MultipeerConnectivity
import Observation

struct SessionInfo: Codable, Equatable {
    var title: String
    var master: String
    var participants: [String]
    var audioDevice: String?
    var channels: [ChannelConfig]
    var rules: [KeywordRule]
}

struct SessionCursor: Codable {
    var epoch: UUID?
    var offset: Int
    var metadata: UUID?
    var newestEvent: UUID? = nil
}

struct SessionPage: Codable {
    var epoch: UUID
    var offset: Int
    var total: Int
    var lines: [Line]
    var metadata: UUID
    var info: SessionInfo?
    var states: [ChannelState]
    var paused: Bool?
    var listening: Bool
    var events: [TriggerLogItem]?
}

@Observable @MainActor
final class SessionLink: NSObject {
    enum Role { case local, master, viewer }
    private(set) var role = Role.local
    var isViewer: Bool { role == .viewer }
    var deviceName = UserDefaults.standard.string(forKey: "LiveCuePeerName") ?? Host.current().localizedName ?? "LiveCue Mac"
    private(set) var code = ""
    var joinCode = ""
    private(set) var status = "Private session"
    private(set) var hosts: [MCPeerID] = []
    private(set) var participants: [String] = []
    private(set) var remoteInfo: SessionInfo?
    private(set) var remoteStates: [ChannelState] = []
    private(set) var remoteLines: [Line] = []
    private(set) var remoteEvents: [TriggerLogItem] = []
    private(set) var remotePaused = false
    private(set) var remoteListening = false
    @ObservationIgnored weak var model: Model?
    @ObservationIgnored private var peer: MCPeerID?
    @ObservationIgnored private var advertiser: MCNearbyServiceAdvertiser?
    @ObservationIgnored private var browser: MCNearbyServiceBrowser?
    @ObservationIgnored private var sessions: [MCPeerID: MCSession] = [:]
    @ObservationIgnored private var host: MCPeerID?
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var retriesLeft = 0
    @ObservationIgnored private var cursor = SessionCursor(epoch: nil, offset: 0, metadata: nil)
    @ObservationIgnored private var latestInfo: SessionInfo?
    @ObservationIgnored private var metadata = UUID()
    @ObservationIgnored var diagnostics: ((String) -> Void)?
    private static let service = "livecue-share"

    private func identity() -> MCPeerID {
        var name = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        while name.utf8.count > 60 { name.removeLast() }
        if name.isEmpty { name = "LiveCue Mac" }
        deviceName = name
        UserDefaults.standard.set(name, forKey: "LiveCuePeerName")
        let id = MCPeerID(displayName: name)
        peer = id
        return id
    }

    func startMaster() {
        leave()
        role = .master
        code = String(format: "%08d", Int.random(in: 0..<100_000_000))
        let service = MCNearbyServiceAdvertiser(peer: identity(), discoveryInfo: ["v":"1"], serviceType: Self.service)
        advertiser = service
        service.delegate = self
        service.startAdvertisingPeer()
        status = "Hosting on this network"
    }

    func browse() {
        guard let model, !model.running, !model.busy else { return }
        leave()
        role = .viewer
        let service = MCNearbyServiceBrowser(peer: identity(), serviceType: Self.service)
        browser = service
        service.delegate = self
        service.startBrowsingForPeers()
        status = "Choose the master Mac"
    }

    private func connection(for other: MCPeerID) -> MCSession {
        let session = MCSession(peer: peer!, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = self
        sessions[other] = session
        return session
    }

    func join(_ master: MCPeerID) {
        guard isViewer, host == nil else { return }
        retryTask?.cancel()
        retriesLeft = 1
        invite(master)
    }

    private func invite(_ master: MCPeerID) {
        guard isViewer, let browser, host == nil else { return }
        host = master
        diagnostics?("Inviting master")
        let session = connection(for: master)
        browser.invitePeer(master, to: session, withContext: Data(joinCode.utf8), timeout: 15)
        status = "Connecting to " + master.displayName
        Task { [weak self, weak session] in
            try? await Task.sleep(for: .seconds(16))
            guard let self, let session, sessions[master] === session, session.connectedPeers.isEmpty else { return }
            diagnostics?("Invitation timed out")
            disconnected(master)
        }
    }

    func leave() {
        retryTask?.cancel()
        retryTask = nil
        retriesLeft = 0
        role = .local
        advertiser?.stopAdvertisingPeer()
        browser?.stopBrowsingForPeers()
        advertiser = nil
        browser = nil
        let old = sessions
        sessions.removeAll()
        for session in old.values { session.disconnect() }
        peer = nil
        host = nil
        participants = []
        hosts = []
        remoteInfo = nil
        remoteLines = []
        remoteEvents = []
        remoteStates = []
        remoteListening = false
        remotePaused = false
        cursor = SessionCursor(epoch: nil, offset: 0, metadata: nil)
        code = ""
        joinCode = ""
        status = "Private session"
    }

    private func disconnected(_ other: MCPeerID) {
        sessions.removeValue(forKey: other)?.disconnect()
        updateParticipants()
        if isViewer {
            host = nil
            remotePaused = false
            remoteListening = false
            remoteStates = remoteStates.map { var state = $0; state.level = 0; state.partial = ""; return state }
            status = "Disconnected. Check the code and rejoin."
            if retriesLeft > 0 {
                retriesLeft -= 1
                let originalCode = joinCode
                retryTask = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    guard let self, isViewer, host == nil, hosts.contains(other), joinCode == originalCode else { return }
                    invite(other)
                }
            }
        }
    }

    private func updateParticipants() {
        participants = sessions.filter { $0.value.connectedPeers.contains($0.key) }.map { $0.key.displayName }.sorted()
    }

    private func request(_ session: MCSession, from master: MCPeerID) throws {
        try session.send(JSONEncoder().encode(cursor), toPeers: [master], with: .reliable)
    }

    func makePage(for request: SessionCursor, model: Model) throws -> SessionPage {
        let total = model.transcriptLineCount
        let offset = request.epoch == model.transcriptEpoch && (0...total).contains(request.offset) ? request.offset : 0
        let info = SessionInfo(title: model.documentDisplayName, master: deviceName, participants: participants,
            audioDevice: model.device?.name, channels: model.channels, rules: model.keywordMatcher.rules)
        if info != latestInfo { latestInfo = info; metadata = UUID() }
        return SessionPage(epoch: model.transcriptEpoch, offset: offset, total: total,
            lines: try model.sharedLines(from: offset, limit: 200), metadata: metadata,
            info: request.metadata == metadata ? nil : info, states: model.channelStates,
            paused: model.paused, listening: model.running, events: request.epoch == model.transcriptEpoch && request.newestEvent == model.triggerLogs.first?.id ? nil : model.triggerLogs)
    }

    func apply(_ page: SessionPage) -> Bool {
        if page.epoch != cursor.epoch { remoteLines = []; cursor.offset = 0 }
        guard page.offset == remoteLines.count, page.total >= page.offset + page.lines.count else { return false }
        remoteLines.append(contentsOf: page.lines)
        if let info = page.info { remoteInfo = info }
        remoteStates = page.states
        if let events = page.events { remoteEvents = events }
        remotePaused = page.paused ?? false
        remoteListening = page.listening
        cursor = SessionCursor(epoch: page.epoch, offset: remoteLines.count, metadata: page.metadata, newestEvent: remoteEvents.first?.id)
        return true
    }

    private func received(_ data: Data, session: MCSession, from other: MCPeerID) {
        guard sessions[other] === session, let model else { return }
        do {
            if role == .master {
                guard data.count <= 1024 else { disconnected(other); return }
                let request = try JSONDecoder().decode(SessionCursor.self, from: data)
                let page = try makePage(for: request, model: model)
                try session.send(JSONEncoder().encode(page), toPeers: [other], with: .reliable)
            } else if isViewer, host == other {
                let page = try JSONDecoder().decode(SessionPage.self, from: data)
                guard apply(page) else { disconnected(other); return }
                retriesLeft = 1
                status = remoteLines.count < page.total ? "Catching up…" : "Following " + other.displayName
                let delay = remoteLines.count < page.total ? 0 : 350
                Task { [weak self, weak session] in
                    try? await Task.sleep(for: .milliseconds(delay))
                    guard let self, let session, sessions[other] === session else { return }
                    do { try request(session, from: other) } catch { diagnostics?("Request failed: " + error.localizedDescription); disconnected(other) }
                }
            }
        } catch {
            diagnostics?("Transfer failed: " + error.localizedDescription)
            disconnected(other)
            status = "Sharing error: " + error.localizedDescription
        }
    }
}

extension SessionLink: MCNearbyServiceAdvertiserDelegate, MCNearbyServiceBrowserDelegate, MCSessionDelegate {
    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer other: MCPeerID,
        withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        // Multipeer delivers invitations on an unspecified queue.
        let reply = InvitationReply(handler: invitationHandler)
        Task { @MainActor in
            diagnostics?("Received invitation")
            guard self.advertiser === advertiser, role == .master, context == Data(code.utf8),
                  sessions[other] == nil else { reply.handler(false, nil); return }
            reply.handler(true, connection(for: other))
        }
    }

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        Task { @MainActor in guard self.advertiser === advertiser else { return }; leave(); status = error.localizedDescription }
    }
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        Task { @MainActor in guard self.browser === browser else { return }; leave(); status = error.localizedDescription }
    }
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer other: MCPeerID, withDiscoveryInfo info: [String:String]?) {
        Task { @MainActor in guard self.browser === browser, info?["v"] == "1", !hosts.contains(other) else { return }; hosts.append(other) }
    }
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer other: MCPeerID) {
        Task { @MainActor in guard self.browser === browser else { return }; hosts.removeAll { $0 == other } }
    }
    nonisolated func session(_ session: MCSession, peer other: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor in
            guard sessions[other] === session else { return }
            diagnostics?("Connection state " + String(state.rawValue))
            if state == .notConnected { disconnected(other) }
            if state == .connected {
                updateParticipants()
                if isViewer {
                    do { try request(session, from: other) } catch { diagnostics?("Request failed: " + error.localizedDescription); disconnected(other) }
                }
            }
        }
    }
    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        Task { @MainActor in received(data, session: session, from: peerID) }
    }
    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName name: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

private struct InvitationReply: @unchecked Sendable {
    let handler: (Bool, MCSession?) -> Void
}
