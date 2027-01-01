//
//  KeychainAccessibilitySemanticsTests.swift
//  CoreKitSecurityTests
//

import Testing
@testable import CoreKitSecurity

/// What each accessibility class promises, asserted WITHOUT the Security
/// framework.
///
/// This suite deliberately never touches `secAttribute`: it is the half of
/// `KeychainAccessibility` that compiles on Linux and Windows, so platform
/// neutral code can reason about accessibility before any driver exists
/// (spec 5293c07b, W0 toward BR-SS-01).
@Suite("KeychainAccessibility semantics")
struct KeychainAccessibilitySemanticsTests {

    @Test("Only the afterFirstUnlock classes are readable while the device is locked")
    func readableWhileLocked() {
        #expect(KeychainAccessibility.afterFirstUnlock.readableWhileLocked)
        #expect(KeychainAccessibility.afterFirstUnlockThisDeviceOnly.readableWhileLocked)
        #expect(!KeychainAccessibility.whenUnlocked.readableWhileLocked)
        #expect(!KeychainAccessibility.whenUnlockedThisDeviceOnly.readableWhileLocked)
    }

    @Test("Only the ThisDeviceOnly classes refuse to migrate to a new device")
    func migratesToANewDevice() {
        #expect(KeychainAccessibility.whenUnlocked.migratesToANewDevice)
        #expect(KeychainAccessibility.afterFirstUnlock.migratesToANewDevice)
        #expect(!KeychainAccessibility.whenUnlockedThisDeviceOnly.migratesToANewDevice)
        #expect(!KeychainAccessibility.afterFirstUnlockThisDeviceOnly.migratesToANewDevice)
    }

    @Test("The two promises are independent — all four combinations exist")
    func allFourCombinationsExist() {
        let pairs = KeychainAccessibility.allCases.map { ($0.readableWhileLocked, $0.migratesToANewDevice) }
        #expect(Set(pairs.map { "\($0)\($1)" }).count == 4)
    }

    @Test("The signing-key case is the one readable while locked and device-bound")
    func signingKeyChoice() {
        let signing = KeychainAccessibility.afterFirstUnlockThisDeviceOnly
        #expect(signing.readableWhileLocked)
        #expect(!signing.migratesToANewDevice)
    }
}
