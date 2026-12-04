// Copyright (c) Tailscale Inc & contributors
// SPDX-License-Identifier: BSD-3-Clause

import XCTest
@testable import TailscaleKit

final class PeerDirectoryTests: XCTestCase {
    func testSnapshotDeltasAndResubscription() throws {
        func event(_ json: String) throws -> Ipn.Notify {
            try JSONDecoder().decode(Ipn.Notify.self, from: Data(json.utf8))
        }
        var directory = PeerDirectory()
        let initial = #"{"InitialStatus":{"Version":"1.106.4","BackendState":"Running","AuthURL":"","CurrentTailnet":{"Name":"lab","MagicDNSSuffix":"lab.ts.net","MagicDNSEnabled":true},"Peer":{"key1":{"ID":"stable","NodeID":12,"HostName":"workstation","DNSName":"dev.lab.ts.net.","TailscaleIPs":["100.64.0.2"],"Online":false,"ExitNode":false,"ExitNodeOption":false}}}}"#
        XCTAssertTrue(directory.apply(try event(initial)))
        XCTAssertEqual(directory.peers.first?.name, "dev")
        XCTAssertEqual(directory.peers.first?.publicKey, "key1")

        let delta = #"{"PeersChanged":[{"ID":12,"Key":"key2","Name":"dev.lab.ts.net.","Addresses":["100.64.0.2/32"],"Online":true},{"ID":15,"Key":"key3","Name":"new.lab.ts.net."}],"SelfChange":{"ID":9,"Key":"self","Name":"phone.lab.ts.net."}}"#
        XCTAssertTrue(directory.apply(try event(delta)))
        XCTAssertEqual(directory.peers.map(\.publicKey), ["key2", "key3"])
        XCTAssertEqual(directory.peers.first?.online, true)
        XCTAssertEqual(directory.peers.first?.addresses, ["100.64.0.2"])
        XCTAssertEqual(directory.localPeer?.name, "phone")
        XCTAssertFalse(directory.apply(try event(#"{"State":6}"#)))
        XCTAssertTrue(directory.apply(try event(#"{"PeersRemoved":[12]}"#)))
        XCTAssertEqual(directory.peers.map(\.id), [15])

        let emptyBaseline = #"{"InitialStatus":{"Version":"1.106.4","BackendState":"Running","AuthURL":""}}"#
        XCTAssertTrue(directory.apply(try event(emptyBaseline)))
        XCTAssertTrue(directory.peers.isEmpty)
        XCTAssertNil(directory.localPeer)
    }
}
