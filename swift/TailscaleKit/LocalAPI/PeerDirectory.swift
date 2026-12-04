// Copyright (c) Tailscale Inc & contributors
// SPDX-License-Identifier: BSD-3-Clause

import Foundation

/// A discovery view of one node. NodeID identifies directory entries across
/// key rotation. The public key identifies the current peer to library clients.
public struct DiscoveredPeer: Equatable, Sendable {
    public let id: Tailcfg.NodeID
    public let publicKey: String
    public let name: String
    public let dnsName: String
    public let addresses: [String]
    public let os: String?
    public let online: Bool
}

/// One IPN watcher owns a directory. Each initial status replaces its baseline,
/// including an empty peer set after a reconnect or tailnet switch.
public struct PeerDirectory: Sendable {
    private var byID: [Tailcfg.NodeID: DiscoveredPeer] = [:]
    private var dnsSuffix = ""
    public private(set) var localPeer: DiscoveredPeer?
    public var peers: [DiscoveredPeer] { byID.values.sorted { $0.id < $1.id } }

    public init() {}

    /// Returns true when the watcher supplied a peer baseline or delta.
    @discardableResult
    public mutating func apply(_ notify: Ipn.Notify) -> Bool {
        if let status = notify.InitialStatus {
            dnsSuffix = status.CurrentTailnet?.MagicDNSSuffix ?? ""
            localPeer = status.SelfStatus.flatMap { peer(from: $0, key: $0.PublicKey ?? "") }
            byID.removeAll(keepingCapacity: true)
            for (key, entry) in status.Peer ?? [:] where entry.InNetworkMap != false {
                if let value = peer(from: entry, key: key) { byID[value.id] = value }
            }
        }
        if let node = notify.SelfChange { localPeer = peer(from: node) }
        for id in notify.PeersRemoved ?? [] { byID.removeValue(forKey: id) }
        for node in notify.PeersChanged ?? [] { byID[node.ID] = peer(from: node) }
        return notify.InitialStatus != nil || notify.PeersChanged != nil || notify.PeersRemoved != nil
    }

    private func peer(from status: IpnState.PeerStatus, key: String) -> DiscoveredPeer? {
        guard let id = status.NodeID, id != 0 else { return nil }
        return DiscoveredPeer(id: id, publicKey: key,
            name: displayName(dns: status.DNSName, hostname: status.HostName),
            dnsName: status.DNSName, addresses: status.TailscaleIPs ?? [],
            os: status.OS, online: status.Online)
    }

    private func peer(from node: Ipn.NodeChange) -> DiscoveredPeer {
        let name = node.ComputedName.flatMap { $0.isEmpty ? nil : $0 }
        return DiscoveredPeer(id: node.ID, publicKey: node.Key,
            name: name ?? displayName(dns: node.Name, hostname: node.Hostinfo?.Hostname ?? ""),
            dnsName: node.Name,
            addresses: (node.Addresses ?? []).map { String($0.prefix { $0 != "/" }) },
            os: node.Hostinfo?.OS, online: node.Online ?? false)
    }

    private func displayName(dns: String, hostname: String) -> String {
        let name = dns.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let suffix = dnsSuffix.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if !suffix.isEmpty && name.lowercased().hasSuffix("." + suffix.lowercased()) {
            return String(name.dropLast(suffix.count + 1))
        }
        return name.isEmpty ? hostname : name
    }
}
