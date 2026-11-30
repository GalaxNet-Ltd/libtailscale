// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import TailscaleKit

actor HelloModel: MessageConsumer {
    private let logger: LogSink

    init(logger: LogSink) {
        self.logger = logger
    }

    // MARK: - Message Consumer

    private var directory = Ipn.PeerDirectory()

    func notify(_ notify: TailscaleKit.Ipn.Notify) {
        if directory.apply(notify) {
            peers = directory.peers
            peersHandlers.values.forEach { $0(peers) }
        }

        if let s = notify.State {
            logger.log("State: \(s)")
            state = s
            stateHandlers.values.forEach { $0(s) }
        }
    }

    func error(_ error: any Error) {
        logger.log("\(error)")
    }

    // MARK: - Stream Publishers

    // Alternatively, use Combine publishers

    var state: Ipn.State?
    var peers: [Ipn.DiscoveredPeer]?

    private var stateHandlers: [UUID: ((Ipn.State?) -> Void)] = [:]
    private func removeStateHandler(_ uuid: UUID) {
        stateHandlers[uuid] = nil
    }

    private var peersHandlers: [UUID: (([Ipn.DiscoveredPeer]?) -> Void)] = [:]
    private func removePeersHandler(_ uuid: UUID) {
        peersHandlers[uuid] = nil
    }

    var peersStream: AsyncStream<[Ipn.DiscoveredPeer]?> {
        AsyncStream { continuation in
            let uuid = UUID()

            self.peersHandlers[uuid] = { peers in
                _ = continuation.yield(peers)
            }
            continuation.onTermination = { _ in
                Task { await self.removePeersHandler(uuid) }
            }
        }
    }

    var stateStream: AsyncStream<Ipn.State?> {
        AsyncStream { continuation in
            let uuid = UUID()
            self.stateHandlers[uuid] = { state in
                _ = continuation.yield(state)
            }
            continuation.onTermination = { _ in
                Task { await self.removeStateHandler(uuid) }
            }
        }
    }
}
