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
        #expect(settings.visibleTabs == [.terminal, .note, .shelf, .launcher, .snippets, .features])
        #expect(settings.kinds(in: .left) == [.terminal, .note, .shelf])
        #expect(settings.featureKinds == [.keepAwake, .timer, .stopwatch])
    }

    @Test func tabsStayWithinTheLimit() {
        var settings = IslandSettings()
        for kind in IslandTabKind.allCases { settings.move(kind, to: .right) }
        #expect(settings.kinds(in: .right).count == IslandItem.maxPerSide)
        for kind in IslandTabKind.allCases { settings.move(kind, to: .left) }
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
        #expect(loaded.visibleTabs == [.terminal, .note, .shelf, .launcher])
    }

    @Test func featuresHoldsAnyFeatureButItself() {
        var settings = IslandSettings()
        settings.move(.note, to: .features, before: .timer)
        #expect(settings.featureKinds == [.keepAwake, .note, .timer, .stopwatch])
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
        settings.timerMinutes = [2, 3, 120]
        settings.mirrorCamera = "camera-id"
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

    @Test func minuteChoicesStayTidy() {
        #expect(IslandSettings.tidyMinutes([30, 0, 5, 30, 2000, 1]) == [1, 5, 30])
        #expect(IslandSettings.tidyMinutes(Array(1...20)).count == IslandSettings.maxMinuteChoices)
    }
}
