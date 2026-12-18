import Foundation
import XCTest

final class BridgePairingTests: XCTestCase {
    func testSwitchKeepsSeparatePairingsAndCloudExpiry() throws {
        let cloud = try XCTUnwrap(BridgePairing(address: "https://192.0.2.1", token: "cloud-fixture", expires: 100))
        let home = try XCTUnwrap(BridgePairing(address: "http://192.168.1.66:8765", token: "home-fixture"))
        var profiles = BridgeProfiles(legacy: cloud)
        XCTAssertEqual(profiles.selected, .aws)
        profiles.selected = .home
        XCTAssertNil(profiles.active)
        profiles[.home] = home

        var restored = try JSONDecoder().decode(BridgeProfiles.self, from: JSONEncoder().encode(profiles))
        XCTAssertEqual(restored.active, home)
        XCTAssertFalse(home.isExpired(now: 100))
        restored.selected = .aws
        XCTAssertEqual(restored.active, cloud)
        XCTAssertTrue(restored.active?.isExpired(now: 100) == true)
    }

    func testLegacyLANPairingMigratesToHome() throws {
        let home = try XCTUnwrap(BridgePairing(address: "http://192.168.1.66:8765", token: "home-fixture"))
        let profiles = BridgeProfiles(legacy: home)
        XCTAssertEqual(profiles.selected, .home)
        XCTAssertEqual(profiles.active, home)
        XCTAssertNil(profiles[.aws])
    }

    func testOlderSaveWithoutPowerSwitchStillLoads() throws {
        let home = try XCTUnwrap(BridgePairing(address: "http://192.168.1.66:8765", token: "home-fixture"))
        let old = try JSONEncoder().encode(BridgeProfiles(legacy: home))
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("awsPower"))
        let profiles = try JSONDecoder().decode(BridgeProfiles.self, from: old)
        XCTAssertEqual(profiles.selected, .home)
        XCTAssertNil(profiles.awsPower)
        XCTAssertNil(profiles.autoFallback)
    }

    func testPowerSwitchRoundTripsAndRejectsOtherHosts() throws {
        let power = try XCTUnwrap(AWSPowerSwitch(url: " https://abc123.lambda-url.us-east-2.on.aws/ ",
                                                 token: "abcdefghijklmnopqrstuvwxyz0123456789ABCD"))
        var profiles = BridgeProfiles()
        profiles.awsPower = power; profiles.autoFallback = true
        let restored = try JSONDecoder().decode(BridgeProfiles.self, from: JSONEncoder().encode(profiles))
        XCTAssertEqual(restored.awsPower, power)
        XCTAssertEqual(restored.autoFallback, true)
        XCTAssertNil(AWSPowerSwitch(url: "http://abc.lambda-url.us-east-2.on.aws/", token: String(repeating: "a", count: 40)))
        XCTAssertNil(AWSPowerSwitch(url: "https://example.com/", token: String(repeating: "a", count: 40)))
        XCTAssertNil(AWSPowerSwitch(url: "https://abc.lambda-url.us-east-2.on.aws/", token: "short"))
    }

    func testAutoFallbackPrefersHomeWhenItAnswers() {
        XCTAssertEqual(BridgeRoute.target(autoFallback: true, hasHome: true, hasAWS: true, selected: .aws, homeReachable: true), .home)
        XCTAssertEqual(BridgeRoute.target(autoFallback: true, hasHome: true, hasAWS: true, selected: .home, homeReachable: false), .aws)
        XCTAssertEqual(BridgeRoute.target(autoFallback: false, hasHome: true, hasAWS: true, selected: .home, homeReachable: false), .home)
        XCTAssertEqual(BridgeRoute.target(autoFallback: true, hasHome: true, hasAWS: false, selected: .home, homeReachable: false), .home)
    }
}
