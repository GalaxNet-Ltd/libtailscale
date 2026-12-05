// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import XCTest
@testable import TailscaleKit

final class TailscaleKitTests: XCTestCase {
    var controlURL: String = ""

    override func setUp() async throws {
        if controlURL == "" {
            var buf = [CChar](repeating:0, count: 1024)
            let res = buf.withUnsafeMutableBufferPointer { ptr in
                return run_control(ptr.baseAddress!, 1024)
            }
            let len = buf.firstIndex(where: { $0 == 0 }) ?? 0
            let str = buf[0..<len]
            controlURL = String(validating: str, as: UTF8.self) ?? ""
            guard !controlURL.isEmpty else {
                throw TailscaleError.invalidControlURL
            }
            if res == 0 {
                print("Started control with url \(controlURL)")
            }
        }
    }

    override func tearDown() async throws {
        stop_control()
        if FileManager.default.fileExists(atPath: testDirectory.path) {
            try FileManager.default.removeItem(at: testDirectory)
        }
    }

    func testV4() async throws {
        try await runConnectionTests(for: .v4)
    }

    func testV6() async throws {
        try await runConnectionTests(for: .v6)
    }

    func runConnectionTests(for netType: IPAddrType) async throws {
        let receiver = try TailscaleNode(config: mockConfig(), logger: BlackholeLogger())
        let sender = try TailscaleNode(config: mockConfig(), logger: BlackholeLogger())
        addTeardownBlock {
            try await sender.close()
            try await receiver.close()
        }
        try await receiver.up()
        try await sender.up()
        let addresses = try await receiver.addrs()
        let host: String
        switch netType {
        case .v4: host = try XCTUnwrap(addresses.ip4)
        case .v6: host = "[" + (try XCTUnwrap(addresses.ip6)) + "]"
        case .none: return XCTFail("Expected an IP family")
        }
        let receiverHandle = await receiver.tailscale
        let senderHandle = await sender.tailscale
        var listener: Int32 = -1
        guard tailscale_listen(try XCTUnwrap(receiverHandle), "tcp", ":8081", &listener) == 0 else {
            return XCTFail("Failed to listen on the receiver")
        }
        defer { Darwin.close(listener) }
        var outbound: Int32 = -1
        guard tailscale_dial_with_timeout(try XCTUnwrap(senderHandle), "tcp", host + ":8081", 10, &outbound) == 0 else {
            return XCTFail("Failed to dial receiver over " + host)
        }
        defer { Darwin.close(outbound) }
        try requireReadable(listener)
        var inbound: Int32 = -1
        guard tailscale_accept(listener, &inbound) == 0 else { return XCTFail("Accept failed") }
        defer { Darwin.close(inbound) }
        try transfer(byte: 17, from: outbound, to: inbound)
        // The existing TCP stream must carry data in both directions after the UDP sockets change.
        try await sender.forceRebind()
        try transfer(byte: 35, from: outbound, to: inbound)
        try transfer(byte: 91, from: inbound, to: outbound)

        let watcher = MessageReader(startupTimeout: 3)
        try await watcher.start(node: try XCTUnwrap(senderHandle), mask: [.initialStatus, .peerChanges])
        defer { watcher.stop() }
        var events = watcher.messages.makeAsyncIterator()
        let first = try await events.next()
        let notify = try JSONDecoder().decode(Ipn.Notify.self, from: XCTUnwrap(first).data)
        var directory = PeerDirectory()
        XCTAssertTrue(directory.apply(notify))
        XCTAssertEqual(directory.localPeer?.name, "testhost-2")
        let ip = try XCTUnwrap(addresses.ip4)
        let peer = try XCTUnwrap(directory.peers.first { $0.addresses.contains(ip) })
        XCTAssertFalse(peer.publicKey.isEmpty)
        XCTAssertEqual(notify.InitialStatus?.Peer?[peer.publicKey]?.`Protocol`, "wg-v1-ts-pqh-v1")
    }

    private func requireReadable(_ fd: Int32) throws {
        var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        guard poll(&descriptor, 1, 5000) == 1 else { throw POSIXError(.ETIMEDOUT) }
    }

    private func transfer(byte: UInt8, from writer: Int32, to reader: Int32) throws {
        var sent = byte
        XCTAssertEqual(Darwin.write(writer, &sent, 1), 1)
        try requireReadable(reader)
        var received: UInt8 = 0
        XCTAssertEqual(Darwin.read(reader, &received, 1), 1)
        XCTAssertEqual(received, byte)
    }

    private let testDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var hostCount = 0

    func mockConfig() -> Configuration {
        hostCount += 1
        let name = "testhost-" + String(hostCount)
        return Configuration(hostName: name, path: testDirectory.appendingPathComponent(name).path,
                             authKey: nil, controlURL: controlURL, ephemeral: true, disableLogTail: true)
    }

    /// Tests that we can fetch a URL via our proxy (though this isn't a URL
    /// on the tailnet...)
    func testProxy() async throws {
        let config = mockConfig()
        let logger = BlackholeLogger()

        do {
            let ts1 = try TailscaleNode(config: config, logger: logger)
            addTeardownBlock { try await ts1.close() }
            try await ts1.up()

            let (sessionConfig, _) = try await URLSessionConfiguration.tailscaleSession(ts1)
            let session = URLSession(configuration: sessionConfig)

            let url = URL(string: "https://tailscale.com")!
            let req = URLRequest(url: url)
            let (data, _) = try await session.data(for: req)

            print("Got proxied data \(data.count)")
            XCTAssert(data.count > 0)
        }
    }

    /// Tests that localAPI is functional
    func testStatus() async throws {
        let config = mockConfig()
        let logger = BlackholeLogger()

        do {
            let ts1 = try TailscaleNode(config: config, logger: logger)
            addTeardownBlock { try await ts1.close() }
            try await ts1.up()

            // The local node should be running and online
            let api = LocalAPIClient(localNode: ts1, logger: logger)
            let status = try await api.backendStatus()
            XCTAssertEqual(status.BackendState, "Running")

            let peerStatus = status.SelfStatus!
            XCTAssertTrue(peerStatus.Online)
        } catch {
            XCTFail(error.localizedDescription)
        }
    }
}
