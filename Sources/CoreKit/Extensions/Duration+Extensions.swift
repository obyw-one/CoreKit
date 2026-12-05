import Foundation

public extension Duration {

    /// The seconds a `TimeInterval` API takes.
    var timeIntervalValue: TimeInterval {
        TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1e18
    }

    /// Whole milliseconds, truncated toward zero.
    var wholeMilliseconds: Int {
        Int(self / .milliseconds(1))
    }
}
