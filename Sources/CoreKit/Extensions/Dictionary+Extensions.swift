//
//  Dictionary+Extensions.swift
//  CoreKit
//
//  Extracted from WabiSabi — Created by Jeoffrey Thirot on 14/03/2023.
//

import Foundation

/// `toJSON` and `toJson` serialise an untyped `[String: Any]` tree, which is not `Encodable`, so
/// `JSONCoding` cannot carry them; they stay on `JSONSerialization`.
public extension Dictionary where Key: ExpressibleByStringLiteral, Value: AnyObject {
    // swiftlint:disable:next json_primitive_outside_the_codec
    func toJSON(_ options: JSONSerialization.WritingOptions = [.prettyPrinted]) throws -> Data {
        // swiftlint:disable:next json_primitive_outside_the_codec
        try JSONSerialization.data(withJSONObject: self, options: options)
    }

    // swiftlint:disable:next json_primitive_outside_the_codec
    func toJson(_ options: JSONSerialization.WritingOptions = [.prettyPrinted]) -> Data? {
        try? toJSON(options)
    }

    /// Decodes this dictionary into `DecodableType` through the fleet codec registered in the
    /// container, so a date field is read as an ISO 8601 string.
    func decode<DecodableType: Decodable>(using codec: any JSONCoding = JSONCodec.resolved()) throws -> DecodableType {
        try codec.decode(DecodableType.self, from: try self.toJSON())
    }
}

public extension Dictionary where Key: ExpressibleByStringLiteral, Value: Any {
    // swiftlint:disable:next json_primitive_outside_the_codec
    func toJSON(_ options: JSONSerialization.WritingOptions = [.prettyPrinted]) throws -> Data {
        // swiftlint:disable:next json_primitive_outside_the_codec
        try JSONSerialization.data(withJSONObject: self, options: options)
    }

    // swiftlint:disable:next json_primitive_outside_the_codec
    func toJson(_ options: JSONSerialization.WritingOptions = [.prettyPrinted]) -> Data? {
        try? toJSON(options)
    }

    /// Decodes this dictionary into `DecodableType` through the fleet codec registered in the
    /// container, so a date field is read as an ISO 8601 string.
    func decode<DecodableType: Decodable>(using codec: any JSONCoding = JSONCodec.resolved()) throws -> DecodableType {
        try codec.decode(DecodableType.self, from: try self.toJSON())
    }
}
