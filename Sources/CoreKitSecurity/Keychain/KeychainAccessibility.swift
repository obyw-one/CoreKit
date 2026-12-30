//
//  KeychainAccessibility.swift
//  CoreKitSecurity
//

import Foundation

#if canImport(Security)
import Security
#endif

/// When the Security framework will hand an item's data back.
///
/// Pick the strictest class the caller can live with. A credential a person
/// types in needs no more than ``whenUnlockedThisDeviceOnly``; a signing key a
/// background task must use while the screen is off needs ``afterFirstUnlock``
/// or ``afterFirstUnlockThisDeviceOnly``, because the other two classes make
/// the item unreadable the moment the device locks.
public enum KeychainAccessibility: Sendable, CaseIterable {

    /// Readable only while the device is unlocked.
    case whenUnlocked

    /// Readable only while the device is unlocked, and never copied to a
    /// backup or to another device. ``KeychainManager``'s default.
    case whenUnlockedThisDeviceOnly

    /// Readable from the first unlock after a restart onwards, including while
    /// the device is locked. The class a background task needs.
    case afterFirstUnlock

    /// As ``afterFirstUnlock``, and never copied to a backup or to another
    /// device.
    case afterFirstUnlockThisDeviceOnly

    #if canImport(Security)
    /// The `kSecAttrAccessible` value to store the item under.
    ///
    /// Apple platforms only — the other members of this type describe what a
    /// class promises and compile everywhere, so platform-neutral code can
    /// reason about accessibility without the Security framework.
    public var secAttribute: CFString {
        switch self {
        case .whenUnlocked:
            kSecAttrAccessibleWhenUnlocked
        case .whenUnlockedThisDeviceOnly:
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        case .afterFirstUnlock:
            kSecAttrAccessibleAfterFirstUnlock
        case .afterFirstUnlockThisDeviceOnly:
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        }
    }
    #endif

    /// Whether an item stored under this class survives a restore onto a
    /// different device. `false` means losing the device loses the item.
    public var migratesToANewDevice: Bool {
        switch self {
        case .whenUnlocked, .afterFirstUnlock:
            true
        case .whenUnlockedThisDeviceOnly, .afterFirstUnlockThisDeviceOnly:
            false
        }
    }

    /// Whether the item can be read while the device is locked.
    public var readableWhileLocked: Bool {
        switch self {
        case .afterFirstUnlock, .afterFirstUnlockThisDeviceOnly:
            true
        case .whenUnlocked, .whenUnlockedThisDeviceOnly:
            false
        }
    }
}
