//
//  SecureStorePlatform.swift
//  CoreKitSecurity
//

import Foundation

/// Names the platform a store is refusing on, so
/// ``SecureStoreUnavailable/noBackendOnThisPlatform(platform:)`` says
/// something a reader can act on rather than "this platform".
public enum SecureStorePlatform {

    /// The running platform's name.
    public static var name: String {
        #if os(macOS)
        "macOS"
        #elseif os(iOS)
        "iOS"
        #elseif os(tvOS)
        "tvOS"
        #elseif os(watchOS)
        "watchOS"
        #elseif os(visionOS)
        "visionOS"
        #elseif os(Linux)
        "Linux"
        #elseif os(Windows)
        "Windows"
        #else
        "an unrecognised platform"
        #endif
    }
}
