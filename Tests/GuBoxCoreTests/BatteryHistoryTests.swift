import Foundation
import Testing
@testable import GuBoxCore

@Suite("Battery history")
struct BatteryHistoryTests {
    @Test func readsThePowerLog() {
        let log = """
        2026-12-23 21:48:10 +0800 Assertions          \tSummary- [System: PrevIdle DeclUser kDisp] Using AC(Charge: 62)          \n\
        2026-12-16 23:20:46 +0800 DarkWake            \tDarkWake from Deep Idle [CDNP] : due to wifibt/ Using BATT (Charge:57%) 45 secs   \n\
        2026-12-16 23:19:00 +0800 Sleep               \tEntering Sleep state due to 'Maintenance Sleep':TCPKeepAlive=active Using Batt (Charge:58%) 106 secs
        """
        #expect(BatteryHistoryReader.samples(in: log) == [
            BatterySample(date: Date(timeIntervalSince1970: 1_797_434_340), level: 0.58, onPower: false),
            BatterySample(date: Date(timeIntervalSince1970: 1_797_434_446), level: 0.57, onPower: false),
            BatterySample(date: Date(timeIntervalSince1970: 1_798_033_690), level: 0.62, onPower: true)
        ])
    }

    @Test func skipsOtherLines() {
        let log = """
        Total Sleep/Wakes since boot: 12 (Charge: 40)
        2026-12-23 21:48:10 +0800 Assertions PID 1(x) Created PreventUserIdleSystemSleep
        2026-12-23 21:48:10 +0800 Sleep Using Batt (Charge:400%)
        """
        #expect(BatteryHistoryReader.samples(in: log).isEmpty)
    }
}
