import Foundation
import Testing

@testable import CoreKit

@Suite("JSONValue literals")
struct JSONValueLiteralsTests {

    @Test("a string literal is a string")
    func stringLiteral() {
        let value: JSONValue = "spec"
        #expect(value == .string("spec"))
    }

    @Test("an integer literal is an integer, never a double")
    func integerLiteral() {
        let value: JSONValue = 5
        #expect(value == .integer(5))
    }

    @Test("a float literal is a double")
    func floatLiteral() {
        let value: JSONValue = 0.5
        #expect(value == .double(0.5))
    }

    @Test("a boolean literal is a bool, not 0 or 1")
    func booleanLiteral() {
        let yes: JSONValue = true
        let no: JSONValue = false
        #expect(yes == .bool(true))
        #expect(no == .bool(false))
    }

    @Test("nil is .null, and an optional JSONValue set to nil stays absent")
    func nilLiteral() {
        let value: JSONValue = nil
        let absent: JSONValue? = nil
        #expect(value == .null)
        #expect(absent == nil)
    }

    @Test("an array literal nests every kind")
    func arrayLiteral() {
        let value: JSONValue = ["a", 1, 2.5, true, nil, ["b"]]
        #expect(value == .array([.string("a"), .integer(1), .double(2.5), .bool(true), .null, .array([.string("b")])]))
    }

    @Test("a dictionary literal is an object, and a repeated key keeps the last value")
    func dictionaryLiteral() {
        let value: JSONValue = ["name": "x", "limit": 5, "parent": nil]
        #expect(value == .object(["name": .string("x"), "limit": .integer(5), "parent": .null]))
        let repeated = JSONValue(dictionaryLiteral: ("name", "x"), ("name", "y"))
        #expect(repeated == .object(["name": .string("y")]))
    }

    @Test("a [String: JSONValue] argument is written as a literal and encodes to the same JSON as the explicit cases")
    func argumentsLiteralEncodesLikeExplicitCases() throws {
        let literal: [String: JSONValue] = ["kind": "spec", "limit": 3, "deep": true, "tags": ["a", "b"]]
        let explicit: [String: JSONValue] = [
            "kind": .string("spec"), "limit": .integer(3), "deep": .bool(true),
            "tags": .array([.string("a"), .string("b")]),
        ]
        #expect(literal == explicit)
        let codec = JSONCodec()
        let decoded = try codec.decode([String: JSONValue].self, from: try codec.encode(literal))
        #expect(decoded == explicit)
    }

    @Test("the conversion back to Foundation keeps an integer an integer")
    func untypedKeepsIntegerKind() {
        let value: JSONValue = ["limit": 5]
        let untyped = value.untyped as? [String: Any]
        #expect((untyped?["limit"] as? NSNumber)?.int64Value == 5)
    }
}
