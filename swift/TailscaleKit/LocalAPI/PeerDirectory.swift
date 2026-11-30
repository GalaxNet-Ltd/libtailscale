// Copyright (c) Tailscale Inc & contributors
// SPDX-License-Identifier: BSD-3-Clause

import Foundation

extension Ipn {
    /// Host discovery fields of a full tailcfg.Node delivered by the IPN bus.
    public struct NodeChange: Codable, Sendable {
        public var ID: Tailcfg.NodeID
        public var Key: Key.NodePublic
        public var Name: String
        public var ComputedName: String?
        public var Addresses: [IP.Prefix]?
        public var Hostinfo: Tailcfg.Hostinfo?
        public var Online: Bool?
    }

    /// The same host identity and display fields from either wire representation.
    public struct DiscoveredPeer: Equatable, Sendable {
        public let nodeID: Tailcfg.NodeID
        public let publicKey: Key.NodePublic
        public let dnsName: String
        public let displayName: String
        public let address: String?
        public let os: String?
        public let online: Bool
    }

    /// A single IPN watch owns this directory. A new initial status replaces its entire baseline.
    public struct PeerDirectory: Sendable {
        private var byID: [Tailcfg.NodeID: DiscoveredPeer] = [:]
        private var dnsSuffix = ""
        public private(set) var selfNode: DiscoveredPeer?
        public var peers: [DiscoveredPeer] { byID.values.sorted { $0.nodeID < $1.nodeID } }

        public init() {}

        /// Returns true when consumers should publish the peer list. Self-only and transport-only
        /// updates can be frequent and do not require rebuilding that list.
        public mutating func apply(_ notify: Notify) -> Bool {
            var publish = false
            if let status = notify.InitialStatus {
                dnsSuffix = status.CurrentTailnet?.MagicDNSSuffix ?? ""
                byID.removeAll(keepingCapacity: true)
                for (key, peer) in status.Peer ?? [:] {
                    // Transport-only status rows lack a control-plane node ID.
                    guard let id = peer.NodeID, id != 0 else { continue }
                    byID[id] = discovered(peer, publicKey: key)
                }
                selfNode = status.SelfStatus.map { discovered($0, publicKey: $0.PublicKey ?? "") }
                // A pre-login status has no network map. Keep cached hosts visible until
                // the control plane supplies a baseline, including a valid empty tailnet.
                publish = status.CurrentTailnet != nil || !byID.isEmpty
            }
            if let node = notify.SelfChange {
                if (selfNode?.nodeID ?? 0) == 0 && node.ID != 0 { publish = true }
                selfNode = discovered(node)
            }
            for node in notify.PeersChanged ?? [] {
                let peer = discovered(node)
                if byID[node.ID] != peer {
                    byID[node.ID] = peer
                    publish = true
                }
            }
            for id in notify.PeersRemoved ?? [] {
                if byID.removeValue(forKey: id) != nil { publish = true }
            }
            return publish
        }

        private func discovered(_ status: IpnState.PeerStatus, publicKey: String) -> DiscoveredPeer {
            DiscoveredPeer(nodeID: status.NodeID ?? 0, publicKey: publicKey, dnsName: status.DNSName,
                           displayName: displayName(dns: status.DNSName, hostname: status.HostName, key: publicKey),
                           address: status.TailscaleIPs?.first, os: status.OS, online: status.Online)
        }

        private func discovered(_ node: NodeChange) -> DiscoveredPeer {
            let display = node.ComputedName.flatMap { $0.isEmpty ? nil : $0 }
            return DiscoveredPeer(nodeID: node.ID, publicKey: node.Key, dnsName: node.Name,
                                  displayName: display ?? displayName(dns: node.Name, hostname: node.Hostinfo?.Hostname, key: node.Key),
                                  address: node.Addresses?.first?.components(separatedBy: "/").first,
                                  os: node.Hostinfo?.OS, online: node.Online ?? false)
        }

        private func displayName(dns: String, hostname: String?, key: String) -> String {
            let dot = CharacterSet(charactersIn: ".")
            let name = dns.trimmingCharacters(in: dot)
            let suffix = dnsSuffix.trimmingCharacters(in: dot)
            if !suffix.isEmpty && name.lowercased().hasSuffix("." + suffix.lowercased()) {
                return String(name.dropLast(suffix.count + 1))
            }
            if !name.isEmpty { return name }
            return hostname.flatMap { $0.isEmpty ? nil : $0 } ?? key
        }
    }
}
