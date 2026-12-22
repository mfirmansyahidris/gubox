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
        #expect(settings.tabs.map(\.kind) == IslandTabKind.allCases)
        #expect(settings.trigger == .click)
        #expect(settings.isEnabled)
        // Clipboard and the tabs that need a permission start off.
        #expect(settings.visibleTabs == [.terminal, .note, .shelf, .launcher, .snippets, .features])
        #expect(settings.tabs.filter { $0.side == .left }.map(\.kind) == [.terminal, .note, .shelf])
        #expect(settings.visibleButtons == [.keepAwake, .timer, .stopwatch])
    }

    @Test func tabsStayWithinTheLimit() {
        var settings = IslandSettings()
        for kind in IslandTabKind.allCases { settings.setTab(kind, visible: true) }
        #expect(settings.visibleTabs.count == IslandTab.maxVisible)
        for side in IslandSide.allCases {
            #expect(settings.tabs.filter { $0.isVisible && $0.side == side }.count <= IslandTab.maxPerSide)
        }
        #expect(!settings.canShowAnotherTab)

        // Too many saved (an older version): the last ones over the limit go off.
        let defaults = freshDefaults()
        var saved = IslandSettings()
        for index in saved.tabs.indices { saved.tabs[index].isVisible = true }
        saved.save(to: defaults)
        let loaded = IslandSettings.load(from: defaults)
        #expect(loaded.visibleTabs.count == IslandTab.maxVisible)
        #expect(loaded.visibleTabs.prefix(3) == [.terminal, .note, .shelf])
    }

    @Test func savesAndLoadsEverything() {
        let defaults = freshDefaults()
        var settings = IslandSettings()
        settings.notchWidth = 230
        settings.notchHeight = 36
        settings.bottomRadius = 12
        settings.color = HexColor(hex: "#8C1214")!
        settings.openAnimation = .slide
        settings.lightEnabled = false
        settings.lightStyle = .shimmer
        settings.lightColor = .custom
        settings.lightWidth = 2
        settings.isEnabled = false
        settings.trigger = .hover
        settings.hoverHint = false
        settings.hoverDelay = 0.4
        settings.closeOnFocusLoss = false
        settings.hotkeyEnabled = false
        settings.tabs.swapAt(0, 1)
        settings.tabs[2].isVisible = false
        settings.buttons[3].isVisible = true
        settings.buttons.swapAt(0, 2)
        settings.tabs[1].side = .right
        settings.terminalFontSize = 14
        settings.terminalScrollback = 10000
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

    @Test func savedTabsGainKindsAddedLater() {
        let saved = [IslandTab(kind: .note, side: .right, isVisible: false), IslandTab(kind: .note, side: .left)]
        let tabs = IslandSettings.complete(saved, defaults: IslandTab.defaults)
        #expect(tabs.first == IslandTab(kind: .note, side: .right, isVisible: false))
        #expect(tabs.count == IslandTabKind.allCases.count)
        #expect(Set(tabs.map(\.kind)) == Set(IslandTabKind.allCases))
    }

    @Test func hexColorRoundTrip() {
        #expect(HexColor(hex: "#0A84FF")?.hex == "#0A84FF")
        #expect(HexColor(hex: "0a84ff")?.hex == "#0A84FF")
        #expect(HexColor(hex: "#12345") == nil)
        #expect(HexColor.black.hex == "#000000")
    }
}
