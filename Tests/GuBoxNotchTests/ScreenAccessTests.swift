import Testing
@testable import GuBoxNotch

@Suite @MainActor struct ScreenAccessTests {
    /// Where the user is at each look, and what macOS would say then.
    private func wait(_ inSettings: [Bool], allowedFrom: Int) async -> (found: Bool, asked: [Int]) {
        var look = -1, asked: [Int] = []
        let found = await ScreenAccess.wait(rounds: inSettings.count, every: .milliseconds(1), isInSettings: {
            look += 1
            return inSettings[look]
        }, isAllowed: {
            asked.append(look)
            return look >= allowedFrom
        })
        return (found, asked)
    }

    @Test func noticesItInSystemSettings() async {
        let result = await wait([false, false, true, true, true], allowedFrom: 3)
        #expect(result.found && result.asked == [2, 3])
    }

    @Test func looksOnceMoreAfterLeaving() async {
        let result = await wait([true, false, false, false], allowedFrom: 1)
        #expect(result.found && result.asked == [0, 1])
    }

    @Test func doesNotLookWhileTheUserIsElsewhere() async {
        let result = await wait([true, false, false, false], allowedFrom: 2)
        #expect(!result.found && result.asked == [0, 1])
    }

    @Test func stopsWhenAskedAgain() async {
        let waiting = Task { await ScreenAccess.wait(every: .seconds(60), isInSettings: { true }, isAllowed: { true }) }
        waiting.cancel()
        #expect(await waiting.value == false)
    }
}
