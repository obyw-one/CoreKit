//
//  Data+Extensions.swift
//  CoreKit
//
//  Extracted from WabiSabi — Created by Jeoffrey Thirot on 04/04/2024.
//  Review obyw-one/CoreKit#21: same rule as `Encodable` — errors surface,
//  the optional is a one-release shim for log one-liners.
//

import Foundation

public extension Data {
    /// Re-serialises JSON bytes pretty-printed. Throws `JSONSerialization`'s
    /// error when the bytes are not JSON instead of returning nil.
    func prettyJSON() throws -> String {
        // WHY: re-serialises arbitrary JSON bytes rather than encoding a Codable, so the fleet codec does not apply — same exemption as Dictionary+Extensions.
        // swiftlint:disable:next json_primitive_outside_the_codec
        let object = try JSONSerialization.jsonObject(with: self, options: [])
        // swiftlint:disable:next json_primitive_outside_the_codec
        let pretty = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted])
        return try pretty.utf8Text()
    }
}
