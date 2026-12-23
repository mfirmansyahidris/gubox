import Foundation
import Testing
@testable import LookoutKit

@Suite("Island settings")
struct IslandSettingsTests {
    private func freshDefaults() -> UserDefaults {
        let name = "lookout.tests.island.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func defaultsWhenNothingSaved() {
        let settings = IslandSettings.load(from: freshDefaults())
        #expect(settings == IslandSettings())
        #expect(settings.notchWidth == nil)
        #expect(settings.openAnimation == .grow)
        #expect(settings.lightStyle == .split)
        #expect(settings.items.map(\.kind) == IslandTabKind.allCases)
        #expect(settings.trigger == .click)
        #expect(settings.isEnabled)
        // Clipboard and the tabs that need a permission start off.
        #expect(settings.visibleTabs == [.terminal, .note, .shelf, .snippets, .features])
        #expect(settings.kinds(in: .left) == [.terminal, .note, .shelf])
        #expect(settings.featureKinds == [.keepAwake, .timer, .stopwatch, .present])
    }

    @Test func tabsStayWithinTheLimit() {
        var settings = IslandSettings()
        for kind in IslandTabKind.allCases { settings.move(kind, to: .right) }
        #expect(settings.kinds(in: .right).count == IslandItem.maxPerSide)
        for kind in IslandTabKind.allCases { settings.move(kind, to: .left) }
        for kind in IslandTabKind.allCases where !settings.visibleTabs.contains(kind) { settings.move(kind, to: .right) }
        #expect(settings.visibleTabs.count == IslandItem.maxTabs)
        #expect(settings.kinds(in: .left).count <= IslandItem.maxPerSide)
        // Full: another tab is refused, but Features still takes it.
        let off = settings.kinds(in: .off).first { $0 != .features }!
        #expect(!settings.canMove(off, to: .left))
        if settings.visibleTabs.contains(.features) {
            #expect(settings.canMove(off, to: .features))
        }

        // Too many saved: the last ones over the limit go off.
        let defaults = freshDefaults()
        var saved = IslandSettings()
        for index in saved.items.indices { saved.items[index].place = .left }
        saved.save(to: defaults)
        let loaded = IslandSettings.load(from: defaults)
        #expect(loaded.visibleTabs == [.terminal, .note, .shelf, .snippets])
    }

    @Test func featuresHoldsAnyFeatureButItself() {
        var settings = IslandSettings()
        settings.move(.note, to: .features, before: .timer)
        #expect(settings.featureKinds == [.keepAwake, .note, .timer, .stopwatch, .present])
        #expect(!settings.visibleTabs.contains(.note))
        #expect(settings.isActive(.note))
        #expect(!settings.canMove(.features, to: .features))
        // Features out of the island: what it held goes off.
        settings.move(.features, to: .off)
        #expect(settings.kinds(in: .features).isEmpty)
        #expect(!settings.isActive(.timer))
        #expect(!settings.canMove(.timer, to: .features))
    }

    @Test func oldTabsAndButtonsCarryOver() throws {
        let defaults = freshDefaults()
        let tabs = #"[{"kind":"note","side":"right","isVisible":true},{"kind":"terminal","side":"left","isVisible":false},{"kind":"features","side":"left","isVisible":true}]"#
        let buttons = #"[{"kind":"clock","isVisible":true},{"kind":"timer","isVisible":false}]"#
        defaults.set(Data(tabs.utf8), forKey: "settings.island.tabs.v3")
        defaults.set(Data(buttons.utf8), forKey: "settings.island.buttons")
        let settings = IslandSettings.load(from: defaults)
        #expect(settings.kinds(in: .right).first == .note)
        #expect(settings.place(of: .terminal) == .off)
        #expect(settings.place(of: .features) == .left)
        #expect(settings.featureKinds.first == .clock)
        #expect(settings.place(of: .timer) == .off)
    }

    @Test func savesAndLoadsEverything() {
        let defaults = freshDefaults()
        var settings = IslandSettings()
        settings.notchWidth = 230
        settings.notchHeight = 36
        settings.bottomRadius = 12
        settings.color = HexColor(hex: "#8C1214")!
        settings.openAnimation = .zoom
        settings.zoomStart = .dot
        settings.lightEnabled = false
        settings.curvedTop = false
        settings.lightStyle = .shimmer
        settings.lightColor = .custom
        settings.lightWidth = 2
        settings.isEnabled = false
        settings.trigger = .hover
        settings.hoverHint = false
        settings.hoverDelay = 0.4
        settings.closeOnFocusLoss = false
        settings.hotkeyEnabled = false
        settings.move(.note, to: .left, before: .terminal)
        settings.move(.shelf, to: .off)
        settings.move(.clock, to: .features, before: .keepAwake)
        settings.move(.terminal, to: .right)
        settings.terminalFontSize = 14
        settings.terminalScrollback = 10000
        settings.featuresColumns = 5
        settings.shelfMode = .move
        settings.keepAwakeMinutes = [5, 90]
        settings.keepAwakeWarning = 300
        settings.timerSeconds = [10, 90, 7200]
        settings.mirrorCamera = "camera-id"
        settings.alerts.style = .card
        settings.alerts.lightEdge = false
        settings.alerts.seconds = 7
        settings.alerts.batteryLevels = [30, 15]
        settings.alerts.charged = true
        settings.alerts.cpu = false
        settings.alerts.cpuPercent = 65
        settings.alerts.memory = true
        settings.alerts.diskGB = 25
        settings.alerts.timerRepeat = false
        settings.alerts.keepAwake = false
        settings.save(to: defaults)

        #expect(IslandSettings.load(from: defaults) == settings)
    }

    @Test func outOfRangeValuesAreClamped() {
        let defaults = freshDefaults()
        defaults.set(5000.0, forKey: "settings.island.notchWidth")
        defaults.set(-3.0, forKey: "settings.island.bottomRadius")
        let settings = IslandSettings.load(from: defaults)
        #expect(settings.notchWidth == IslandSettings.widthRange.upperBound)
        #expect(settings.bottomRadius == 0)
    }

    @Test func savedItemsGainKindsAddedLater() {
        let saved = [IslandItem(kind: .note, place: .off), IslandItem(kind: .note, place: .left)]
        let items = IslandSettings.complete(saved, defaults: IslandItem.defaults)
        #expect(items.first == IslandItem(kind: .note, place: .off))
        #expect(items.count == IslandTabKind.allCases.count)
        #expect(Set(items.map(\.kind)) == Set(IslandTabKind.allCases))
    }

    @Test func hexColorRoundTrip() {
        #expect(HexColor(hex: "#0A84FF")?.hex == "#0A84FF")
        #expect(HexColor(hex: "0a84ff")?.hex == "#0A84FF")
        #expect(HexColor(hex: "#12345") == nil)
        #expect(HexColor.black.hex == "#000000")
    }

    @Test func launcherFoldsIntoTheShelf() throws {
        let saved = #"[{"kind":"terminal","place":"left"},{"kind":"shelf","place":"off"},{"kind":"launcher","place":"right"},{"kind":"note","place":"left"}]"#
        let items = try #require(IslandSettings.savedItems(Data(saved.utf8)))
        #expect(items.map(\.kind) == [.terminal, .shelf, .note])
        #expect(items.first { $0.kind == .shelf }?.place == .right)
        // The shelf already shown keeps its place; the launcher just goes.
        let shown = #"[{"kind":"shelf","place":"left"},{"kind":"launcher","place":"right"}]"#
        #expect(IslandSettings.savedItems(Data(shown.utf8)) == [IslandItem(kind: .shelf, place: .left)])
    }

    @Test func alertSettingsFromAnOlderVersionKeepTheirValues() throws {
        let old = #"{"style":"card","cpuPercent":70}"#
        let alerts = try JSONDecoder().decode(NotchAlertSettings.self, from: Data(old.utf8))
        #expect(alerts.style == .card && alerts.cpuPercent == 70)
        #expect(alerts.timer && alerts.timerRepeat && alerts.batteryLow)
    }

    @Test func alertSettingsStayTidy() {
        #expect(NotchAlertSettings.tidyLevels([5, 20, 0, 20, 300, 10]) == [20, 10, 5])
        #expect(NotchAlertSettings.tidyLevels(Array(1...30)).count == NotchAlertSettings.maxBatteryLevels)
        var alerts = NotchAlertSettings()
        alerts.seconds = 100
        alerts.cpuPercent = 10
        alerts.diskGB = 0
        let tidy = alerts.tidied()
        #expect(tidy.seconds == 15 && tidy.cpuPercent == 50 && tidy.diskGB == 1)
    }

    @Test func timerTimesMoveToSeconds() {
        let defaults = freshDefaults()
        defaults.set([5, 1, 90], forKey: "settings.island.timer.minutes")
        #expect(IslandSettings.load(from: defaults).timerSeconds == [60, 300, 5400])
        #expect(IslandSettings.tidySeconds([30, 2, 30, 100_000, 45]) == [30, 45])
        #expect(TimeChoice.label(seconds: 30) == "30 s")
        #expect(TimeChoice.label(seconds: 90) == "1 min 30 s")
        #expect(TimeChoice.label(seconds: 300) == "5 min")
        #expect(TimeChoice.label(seconds: 5400) == "1 h 30")
        #expect(TimeChoice.label(seconds: 7200) == "2 h")
    }

    @Test func minuteChoicesStayTidy() {
        #expect(IslandSettings.tidyMinutes([30, 0, 5, 30, 2000, 1]) == [1, 5, 30])
        #expect(IslandSettings.tidyMinutes(Array(1...20)).count == IslandSettings.maxMinuteChoices)
    }
}
