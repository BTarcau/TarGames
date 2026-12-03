import Foundation
import Testing

/// How hard the random-game tests push. `BEE_TESTS=quick` plays about a tenth as many random
/// games (and skips the ones that only make sense over many games); anything else is the full run.
/// `ios/test.sh` picks one from what changed.
enum TestDepth {
    static let quick = ProcessInfo.processInfo.environment["BEE_TESTS"] == "quick"

    /// Seeds 1...`full`, or 1...`full`/10 (at least 4) in a quick run.
    static func seeds(_ full: UInt64) -> ClosedRange<UInt64> {
        1...(quick ? max(4, full / 10) : full)
    }
}

extension Trait where Self == ConditionTrait {
    /// Only in a full run: tests whose point is coverage across many games.
    static var fullRunOnly: Self { .enabled(if: !TestDepth.quick, "Full run only (BEE_TESTS=quick)") }
}
