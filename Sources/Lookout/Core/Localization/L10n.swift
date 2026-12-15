import Foundation

/// Typed access to localized strings. Every key lives in `Resources/<lang>.lproj/Localizable.strings`.
/// Views never use raw keys; they read from these namespaces.
enum L10n {
    static func tr(_ key: String, _ arguments: CVarArg...) -> String {
        let format = ResourceBundle.current.localizedString(forKey: key, value: nil, table: nil)
        guard !arguments.isEmpty else { return format }
        return String(format: format, locale: .current, arguments: arguments)
    }

    enum App {
        static var name: String { tr("app.name") }
    }

    enum Sidebar {
        static var features: String { tr("sidebar.features") }
        static var soon: String { tr("sidebar.soon") }
    }

    enum Common {
        static var comingSoon: String { tr("common.comingSoon") }
        static var open: String { tr("common.open") }
    }

    enum Home {
        static var title: String { tr("home.title") }
        static var features: String { tr("home.features") }
        static func subtitle(chip: String, osVersion: String) -> String {
            tr("home.subtitle", chip, osVersion)
        }
    }

    enum Style {
        static var label: String { tr("style.label") }
        static var number: String { tr("style.number") }
        static var ring: String { tr("style.ring") }
        static var graph: String { tr("style.graph") }
        static var bars: String { tr("style.bars") }
    }

    enum Metric {
        static var cpu: String { tr("metric.cpu") }
        static var memory: String { tr("metric.memory") }
        static var network: String { tr("metric.network") }
        static var disk: String { tr("metric.disk") }
        static var systemInfo: String { tr("metric.systemInfo") }
    }

    enum CPU {
        static var user: String { tr("cpu.user") }
        static var system: String { tr("cpu.system") }
        static var idle: String { tr("cpu.idle") }
        static var perCore: String { tr("cpu.perCore") }
        static func cores(_ count: Int) -> String { tr("cpu.cores", count) }
    }

    enum Memory {
        static var used: String { tr("memory.used") }
        static var app: String { tr("memory.app") }
        static var wired: String { tr("memory.wired") }
        static var compressed: String { tr("memory.compressed") }
        static var cached: String { tr("memory.cached") }
        static var free: String { tr("memory.free") }
        static var swap: String { tr("memory.swap") }
        static func usedOfTotal(_ used: String, _ total: String) -> String {
            tr("memory.usedOfTotal", used, total)
        }
    }

    enum Network {
        static var download: String { tr("network.download") }
        static var upload: String { tr("network.upload") }
        static func totalSinceBoot(down: String, up: String) -> String {
            tr("network.totalSinceBoot", down, up)
        }
    }

    enum Disk {
        static var read: String { tr("disk.read") }
        static var write: String { tr("disk.write") }
        static var used: String { tr("disk.used") }
        static func free(_ amount: String) -> String { tr("disk.free", amount) }
        static func freeOfTotal(_ free: String, _ total: String) -> String {
            tr("disk.freeOfTotal", free, total)
        }
    }

    enum Unit {
        static func perSecond(_ amount: String) -> String { tr("unit.perSecond", amount) }
    }

    enum Info {
        static var chip: String { tr("info.chip") }
        static var model: String { tr("info.model") }
        static var cores: String { tr("info.cores") }
        static var memory: String { tr("info.memory") }
        static var macOS: String { tr("info.macOS") }
        static var uptime: String { tr("info.uptime") }
        static var thermal: String { tr("info.thermal") }
        static var lookoutMemory: String { tr("info.lookoutMemory") }
        static func coresValue(performance: Int, efficiency: Int) -> String {
            tr("info.coresValue", performance, efficiency)
        }
    }

    enum Thermal {
        static var nominal: String { tr("thermal.nominal") }
        static var fair: String { tr("thermal.fair") }
        static var serious: String { tr("thermal.serious") }
        static var critical: String { tr("thermal.critical") }
    }

    enum Settings {
        static var appearance: String { tr("settings.appearance") }
        static var appearanceSystem: String { tr("settings.appearance.system") }
        static var appearanceLight: String { tr("settings.appearance.light") }
        static var appearanceDark: String { tr("settings.appearance.dark") }
        static var monitoring: String { tr("settings.monitoring") }
        static var refreshInterval: String { tr("settings.refreshInterval") }
        static var refreshIntervalFooter: String { tr("settings.refreshInterval.footer") }
        static var language: String { tr("settings.language") }
        static var languageFooter: String { tr("settings.language.footer") }
        static func seconds(_ value: Int) -> String { tr("settings.refreshInterval.seconds", value) }
    }

    enum StatusItem {
        static var title: String { tr("statusItem.title") }
        static var style: String { tr("statusItem.style") }
        static var styleIcon: String { tr("statusItem.style.icon") }
        static var styleText: String { tr("statusItem.style.text") }
        static var styleStacked: String { tr("statusItem.style.stacked") }
        static var stylePie: String { tr("statusItem.style.pie") }
        static var footer: String { tr("statusItem.footer") }
        static var labelCPU: String { tr("statusItem.label.cpu") }
        static var labelMemory: String { tr("statusItem.label.memory") }
        static var labelNetwork: String { tr("statusItem.label.network") }
        static var labelDisk: String { tr("statusItem.label.disk") }
    }

    enum Panel {
        static var openDashboard: String { tr("panel.openDashboard") }
        static var settings: String { tr("panel.settings") }
        static var quit: String { tr("panel.quit") }
    }

    enum Section {
        static var home: String { tr("section.home") }
        static var system: String { tr("section.system") }
        static var scroll: String { tr("section.scroll") }
        static var menuBar: String { tr("section.menuBar") }
        static var island: String { tr("section.island") }
        static var settings: String { tr("section.settings") }
        static var systemDescription: String { tr("section.system.description") }
        static var scrollDescription: String { tr("section.scroll.description") }
        static var menuBarDescription: String { tr("section.menuBar.description") }
        static var islandDescription: String { tr("section.island.description") }
    }
}
