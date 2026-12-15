import Foundation

// MARK: - Tailscale CLI JSON (tolerant: every field optional)

struct TailscaleStatus: Codable {
    var backendState: String?
    var peer: [String: TailscalePeer]?

    enum CodingKeys: String, CodingKey {
        case backendState = "BackendState"
        case peer = "Peer"
    }

    static func decode(_ data: Data) -> TailscaleStatus? {
        try? JSONDecoder().decode(TailscaleStatus.self, from: data)
    }

    var backendRunning: Bool? {
        backendState.map { $0 == "Running" }
    }

    func peer(withAddress address: String) -> TailscalePeer? {
        let needle = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nil }
        for peer in (peer ?? [:]).values {
            if let addresses = peer.tailscaleIPs, addresses.contains(needle) {
                return peer
            }
        }
        return nil
    }
}

struct TailscalePeer: Codable {
    var online: Bool?
    var curAddr: String?
    var relay: String?
    var tailscaleIPs: [String]?

    enum CodingKeys: String, CodingKey {
        case online = "Online"
        case curAddr = "CurAddr"
        case relay = "Relay"
        case tailscaleIPs = "TailscaleIPs"
    }
}

// MARK: - Snapshot for the UI

/// What Mirandro knows about Tailscale right now. A nil field means
/// "unknown" — the UI stays blank instead of guessing.
struct TailscaleSnapshot: Equatable, Sendable {
    var backendRunning: Bool?
    var peerOnline: Bool?
    /// true = Direct, false = Relay, nil = unknown. Only trustworthy while
    /// traffic flows (an active session); idle connections have no CurAddr.
    var isDirect: Bool?

    static func make(from status: TailscaleStatus, phoneAddress: String) -> TailscaleSnapshot {
        let peer = status.peer(withAddress: phoneAddress)
        var isDirect: Bool?
        if let current = peer?.curAddr, !current.isEmpty {
            isDirect = true
        } else if let relay = peer?.relay, !relay.isEmpty {
            isDirect = false
        }
        return TailscaleSnapshot(
            backendRunning: status.backendRunning,
            peerOnline: peer?.online,
            isDirect: isDirect
        )
    }
}
