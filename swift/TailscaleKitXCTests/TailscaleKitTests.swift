// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import Darwin
import XCTest
@testable import TailscaleKit

final class TailscaleKitTests: XCTestCase {
    var controlURL: String = ""
    private let stateDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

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
        if FileManager.default.fileExists(atPath: stateDirectory.path) {
            try FileManager.default.removeItem(at: stateDirectory)
        }
    }

    func testV4() async throws {
        try await runConnectionTests(for: .v4)
    }

    func testV6() async throws {
        try await runConnectionTests(for: .v6)
    }

    func runConnectionTests(for netType: IPAddrType) async throws {
        let logger = BlackholeLogger()

        let want = "Hello Tailscale".data(using: .utf8)!

        do {
            let ts1 = try TailscaleNode(config: mockConfig(), logger: logger)
            try await ts1.up()

            let ts2 = try TailscaleNode(config: mockConfig(), logger: logger)
            try await ts2.up()

            let ts1_addr = try await ts1.addrs()
            let ts2_addr = try await ts2.addrs()

            print("ts1 addresses are \(ts1_addr)")
            print("ts2_adddreses are \(ts2_addr)")

            var listenerAddr: String?

            switch netType {
            case .v4:
                listenerAddr = ts1_addr.ip4
            case .v6:
                // barnstar: Validity of listener IPs is loadbearing.  accept fails
                // in the C code if you listen on an invalid addr.
                listenerAddr = if let a = ts1_addr.ip6 { "[\(a)]"} else { nil }
            case .none:
                XCTFail("Invalid IP Type")
            }

            guard let ts1Handle = await ts1.tailscale,
                  let ts2Handle = await ts2.tailscale,
                  let listenerAddr else {
                XCTFail("Setup failed")
                return
            }

            var listener: Int32 = -1
            let listenResult = tailscale_listen(ts1Handle, "tcp", ":8081", &listener)
            guard listenResult == 0 else { throw TailscaleError.fromPosixErrCode(listenResult, "listen") }
            defer { Darwin.close(listener) }

            let outgoing = try await OutgoingConnection(tailscale: ts2Handle,
                                            to: "\(listenerAddr):8081",
                                            proto: .tcp,
                                            logger: logger)
            try await outgoing.connect()
            try waitForData(on: listener)
            var incoming: Int32 = -1
            let acceptResult = tailscale_accept(listener, &incoming)
            guard acceptResult == 0 else { throw TailscaleError.fromPosixErrCode(acceptResult, "accept") }
            let input = FileHandle(fileDescriptor: incoming, closeOnDealloc: true)

            // The already-open stream must still deliver its payload after the UDP rebind.
            try await ts2.forceRebind()

            print("sending \(want)")
            try await outgoing.send(want)

            var received = Data()
            while received.count < want.count {
                try waitForData(on: incoming)
                guard let chunk = try input.read(upToCount: want.count - received.count), !chunk.isEmpty else { break }
                received.append(chunk)
            }
            XCTAssertEqual(received, want)

            print("closing  conn")
            await outgoing.close()

            let watcher = MessageReader(startupTimeout: 5)
            defer { watcher.stop() }
            try await watcher.start(node: ts1Handle, mask: [.initialState, .initialStatus, .peerChanges])
            var messages = watcher.messages.makeAsyncIterator()
            let first = try await messages.next()
            let snapshot = try JSONDecoder().decode(Ipn.Notify.self, from: XCTUnwrap(first).data)
            var directory = Ipn.PeerDirectory()
            XCTAssertTrue(directory.apply(snapshot))
            let peer = try XCTUnwrap(directory.peers.first { $0.address == ts2_addr.ip4 })
            XCTAssertFalse(peer.publicKey.isEmpty)
            XCTAssertEqual(directory.selfNode?.address, ts1_addr.ip4)
            watcher.stop()

            try await ts1.down()
            try await ts2.down()
        } catch {
            XCTFail("Init Failed: \(error)")
        }
    }

    private func waitForData(on fd: Int32) throws {
        var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let result = Darwin.poll(&descriptor, 1, 5_000)
        if result == 0 { throw POSIXError(.ETIMEDOUT) }
        if result < 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    /// The hostCount here is load bearing.  Each mock host must have a unique
    /// path and hostname.
    var hostCount = 0
    func mockConfig() -> Configuration {
        let temp = stateDirectory.appendingPathComponent("tailscale\(hostCount)").path
        hostCount += 1
        return Configuration(
            hostName: "testHost-\(hostCount)",
            path: temp,
            authKey: nil,
            controlURL: controlURL,
            ephemeral: false)
    }


    /// Tests that we can fetch a URL via our proxy (though this isn't a URL
    /// on the tailnet...)
    func testProxy() async throws {
        let config = mockConfig()
        let logger = BlackholeLogger()

        do {
            let ts1 = try TailscaleNode(config: config, logger: logger)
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
