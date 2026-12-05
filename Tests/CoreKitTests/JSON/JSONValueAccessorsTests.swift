import CoreKit
import Foundation
import Testing

@Suite("JSONValue typed reads and Duration units")
struct JSONValueAccessorsTests {

    @Test("each accessor answers its own case and nil for another")
    func accessorsAreStrict() throws {
        let value = try JSONValue(parsingJSON: #"{"s":"a","b":true,"i":2,"d":2.5,"a":[1],"n":null}"#)

        #expect(value["s"]?.stringValue == "a")
        #expect(value["b"]?.boolValue == true)
        #expect(value["i"]?.intValue == 2)
        #expect(value["i"]?.doubleValue == 2)
        #expect(value["d"]?.doubleValue == 2.5)
        #expect(value["d"]?.intValue == nil)
        #expect(value["a"]?.arrayValue == [.integer(1)])
        #expect(value["s"]?.intValue == nil)
        #expect(value["i"]?.boolValue == nil)
        #expect(value["n"]?.objectValue == nil)
        #expect(value["missing"] == nil)
        #expect(value.objectValue?.count == 6)
    }

    @Test("a duration reads as seconds and as whole milliseconds")
    func durationUnits() {
        #expect(Duration.milliseconds(1_500).timeIntervalValue == 1.5)
        #expect(Duration.microseconds(2_999).wholeMilliseconds == 2)
        #expect(Duration.seconds(3).wholeMilliseconds == 3_000)
        #expect(Duration.zero.timeIntervalValue == 0)
    }
}
