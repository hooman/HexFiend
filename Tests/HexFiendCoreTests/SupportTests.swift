import TestSupport
import Testing

/// A check that cannot fail is worth nothing, so the checks are checked as well.
@Suite struct SupportTests {
    private final class Thing {}

    @Test func `notices what is let go and what is kept`() async throws {
        #expect(try await isReleased { Thing() })
        var kept: [Thing] = []
        let isReleased = try await isReleased {
            let thing = Thing()
            kept.append(thing)
            return thing
        }
        #expect(!isReleased && kept.count == 1)
    }
}
