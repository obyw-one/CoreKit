//  TOMLLimit.swift
//  CoreKit
//
//  Purpose: the decoding limits the facade enforces itself, and the neutral tree it walks to do it.
//  Dependencies: Foundation

import Foundation

// MARK: - TOMLLimit

/// A decoding limit ``TOMLCoder`` enforces on every document, whichever
/// backing is installed.
public enum TOMLLimit: String, Sendable, Equatable, CaseIterable, CustomStringConvertible {

    /// Bytes of UTF-8 in the document.
    case inputSize
    /// Depth of nested tables and arrays.
    case depth
    /// Elements in one array.
    case arrayLength
    /// Tables in the document.
    case tableCount
    /// Keys in one table.
    case keyCount
    /// Characters in one string value.
    case stringLength

    public var description: String {
        switch self {
        case .inputSize: "the document size in bytes"
        case .depth: "the nesting depth"
        case .arrayLength: "an array's length"
        case .tableCount: "the number of tables"
        case .keyCount: "a table's key count"
        case .stringLength: "a string's length"
        }
    }
}

// MARK: - TOMLNode

/// A parsed TOML document in CoreKit's own vocabulary.
///
/// The facade walks this to enforce ``TOMLLimit``, so the limits hold even
/// when a backing enforces none. No backing type appears in it.
public enum TOMLNode: Sendable, Equatable {
    case table([String: TOMLNode])
    case array([TOMLNode])
    case string(String)
    case scalar
}
