import Foundation
import Testing
@testable import GuBoxCore

@Suite("App usage")
struct AppUsageTests {
    @Test func helpersCountAsTheirApp() {
        #expect(AppUsageReader.appName(path: "/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper") == "Google Chrome")
        #expect(AppUsageReader.appName(path: "/usr/sbin/cfprefsd") == "cfprefsd")
    }

    @Test func readsCPUTimes() {
        #expect(AppUsageReader.cpuTimes(in: "    1 145:57.44\n  407   0:01.50\n 9 1:02:03.00\nbad line here\n") == [1: 8757.44, 407: 1.5, 9: 3723])
    }

    @Test func readsTraffic() {
        let text = ",bytes_in,bytes_out,\nClaude Helper.14364,100,20,\ncom.apple.Web.206,5,0,\n"
        #expect(AppUsageReader.traffic(in: text) == [14364: 120, 206: 5])
    }

    /// The first read has nothing to compare with; the second sees this very process.
    @Test func secondReadHasTheApps() async throws {
        let reader = AppUsageReader()
        #expect(await reader.read() == nil)
        let apps = try #require(await reader.read())
        #expect(apps.contains { $0.memory > 1_000_000 })
        #expect(apps.allSatisfy { $0.cpu >= 0 && $0.cpu < 1.5 && $0.watts >= 0 && $0.network >= 0 })
    }
}
