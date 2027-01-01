//
//  TenantLeaf.swift
//  CoreKit
//
//  A program's own corner of a base directory. Opaque on purpose: the type
//  carries a validated segment and offers no way to read it back out, so one
//  program cannot compose another's root from it.
//

import Foundation

// MARK: - TenantLeaf

/// The single name a program occupies below a base directory.
///
/// Each program declares its own. CoreKit knows the SHAPE of a leaf and never
/// which leaves exist, which is what keeps this layer generic.
public struct TenantLeaf: Sendable, Hashable {

    private let segment: PathSegment

    /// - Parameter segment: the program's own name, already validated as a
    ///   segment — so a leaf can never be a path, and never a traversal.
    public init(_ segment: PathSegment) {
        self.segment = segment
    }

    /// The leaf's name below `base`.
    ///
    /// - Parameter base: the directory the leaf sits in.
    /// - Returns: the directory URL for this leaf.
    fileprivate func url(under base: URL) -> URL {
        base.appending(path: segment.rawValue, directoryHint: .isDirectory)
    }
}

// MARK: - TenantRoot

/// One program's root: a base directory, plus the leaf it occupies.
///
/// Built so that two distinct leaves produce roots neither of which contains
/// the other — cross-tenant reach is not forbidden by a rule, it is simply
/// not expressible.
public struct TenantRoot: Sendable, Equatable {

    /// The resolved directory this tenant owns.
    public let url: URL

    /// - Parameters:
    ///   - base: a base directory, normally from ``XDGBase/resolve(_:environment:home:)``.
    ///   - leaf: the program's own leaf.
    public init(base: URL, leaf: TenantLeaf) {
        url = leaf.url(under: base).standardizedFileURL
    }
}
