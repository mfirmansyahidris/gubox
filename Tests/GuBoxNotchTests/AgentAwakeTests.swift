import Foundation
import Testing
@testable import GuBoxNotch

@MainActor
struct AgentAwakeTests {
    @Test func sessionsShareItAndTheLastOneEndsIt() {
        let actions = IslandActions()
        defer { actions.stopKeepingAwake() }
        #expect(actions.keepAwake(minutes: 60, agent: "a").isDone)
        #expect(actions.keepAwake(minutes: 30, agent: "b").isDone)
        #expect(actions.keepsAwake && !actions.lid.isNeeded)
        #expect(actions.keepAwakeUntil!.timeIntervalSinceNow > 55 * 60)
        _ = actions.keepAwake(minutes: nil, agent: "a")
        #expect(actions.keepsAwake)
        #expect(actions.keepAwakeUntil!.timeIntervalSinceNow < 32 * 60)
        _ = actions.keepAwake(minutes: nil, agent: "b")
        #expect(!actions.keepsAwake)
    }

    @Test func leavesTheUsersOwnAlone() {
        let actions = IslandActions()
        defer { actions.stopKeepingAwake() }
        actions.keepAwake(minutes: nil, lid: false)
        _ = actions.keepAwake(minutes: 5, agent: "a")
        #expect(actions.keepsAwake && actions.keepAwakeUntil == nil)
        _ = actions.keepAwake(minutes: nil, agent: "a")
        #expect(actions.keepsAwake)
    }
}
