import PluggedInCore
import Testing

@testable import ScreenFeature

@MainActor
struct InputQueueTests {
    @Test func skipsOldPositionsButKeepsWhereButtonsChange() async throws {
        let engine = FakeScreenEngine()
        let queue = InputQueue(engine: engine)
        // Nothing is sent before the first suspension, so all of these wait together.
        for x in 1...3 { queue.add(.pointer(ScreenPoint(x: x, y: 0), buttons: [])) }
        for x in 10...13 { queue.add(.pointer(ScreenPoint(x: x, y: 0), buttons: .primary)) }
        queue.add(.pointer(ScreenPoint(x: 14, y: 0), buttons: []))

        let expected: [ScreenInput] = [
            .pointer(ScreenPoint(x: 3, y: 0), buttons: []),
            .pointer(ScreenPoint(x: 10, y: 0), buttons: .primary),
            .pointer(ScreenPoint(x: 13, y: 0), buttons: .primary),
            .pointer(ScreenPoint(x: 14, y: 0), buttons: []),
        ]
        while engine.receivedInput.count < expected.count { await Task.yield() }
        #expect(engine.receivedInput == expected)
    }
}
