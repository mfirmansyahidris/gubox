import Foundation

/// Typed access to localized strings. Every key lives in `Resources/<lang>.lproj/Localizable.strings`.
/// Views never use raw keys; they read from these namespaces.
public enum L10n {
    public static func tr(_ key: String, _ arguments: CVarArg...) -> String {
        let format = ResourceBundle.current.localizedString(forKey: key, value: nil, table: nil)
        guard !arguments.isEmpty else { return format }
        return String(format: format, locale: .current, arguments: arguments)
    }

    public enum App {
        public static var name: String { tr("app.name") }
    }

    public enum Sidebar {
        public static var features: String { tr("sidebar.features") }
        public static var soon: String { tr("sidebar.soon") }
        public static var notInstalled: String { tr("sidebar.notInstalled") }
        public static var notInstalledBadge: String { tr("sidebar.notInstalled.badge") }
    }

    public enum Common {
        public static var comingSoon: String { tr("common.comingSoon") }
        public static var open: String { tr("common.open") }
    }

    public enum Install {
        public static func title(_ feature: String) -> String { tr("install.title", feature) }
        public static var body: String { tr("install.body") }
        public static var copy: String { tr("install.copy") }
        public static var copied: String { tr("install.copied") }
        public static var checkAgain: String { tr("install.checkAgain") }
    }

    public enum Scroll {
        public static var natural: String { tr("scroll.natural") }
        public static var standard: String { tr("scroll.standard") }
        public static var mouse: String { tr("scroll.mouse") }
        public static var trackpad: String { tr("scroll.trackpad") }
        public static var noMouse: String { tr("scroll.noMouse") }
        public static var trackpadCaption: String { tr("scroll.trackpad.caption") }
        public static var directionsFooter: String { tr("scroll.directions.footer") }
        public static var reverseHorizontal: String { tr("scroll.reverseHorizontal") }
        public static var reverseHorizontalCaption: String { tr("scroll.reverseHorizontal.caption") }
        public static var startAtLoginCaption: String { tr("scroll.startAtLogin.caption") }
        public static var testArea: String { tr("scroll.testArea") }
        public static func testLine(_ number: Int) -> String { tr("scroll.testLine", number) }
        public static var accessTitle: String { tr("scroll.access.title") }
        public static var accessNeeded: String { tr("scroll.access.needed") }
        public static var accessGranted: String { tr("scroll.access.granted") }
        public static var accessChecking: String { tr("scroll.access.checking") }
        public static var accessRequest: String { tr("scroll.access.request") }
        public static var accessOpenSettings: String { tr("scroll.access.openSettings") }
        public static var accessSteps: String { tr("scroll.access.steps") }
    }

    public enum Home {
        public static var title: String { tr("home.title") }
        public static var features: String { tr("home.features") }
        public static func subtitle(chip: String, osVersion: String) -> String {
            tr("home.subtitle", chip, osVersion)
        }
    }

    public enum Style {
        public static var label: String { tr("style.label") }
        public static var number: String { tr("style.number") }
        public static var ring: String { tr("style.ring") }
        public static var graph: String { tr("style.graph") }
        public static var bars: String { tr("style.bars") }
    }

    public enum Metric {
        public static var cpu: String { tr("metric.cpu") }
        public static var memory: String { tr("metric.memory") }
        public static var network: String { tr("metric.network") }
        public static var disk: String { tr("metric.disk") }
        public static var diskActivity: String { tr("metric.diskActivity") }
        public static var diskSpace: String { tr("metric.diskSpace") }
        public static var chipTemperature: String { tr("metric.chipTemperature") }
        public static var ssdTemperature: String { tr("metric.ssdTemperature") }
        public static var batteryTemperature: String { tr("metric.batteryTemperature") }
        public static var systemInfo: String { tr("metric.systemInfo") }
    }

    public enum CPU {
        public static var user: String { tr("cpu.user") }
        public static var system: String { tr("cpu.system") }
        public static var idle: String { tr("cpu.idle") }
        public static var perCore: String { tr("cpu.perCore") }
        public static func cores(_ count: Int) -> String { tr("cpu.cores", count) }
    }

    public enum Memory {
        public static var used: String { tr("memory.used") }
        public static var app: String { tr("memory.app") }
        public static var wired: String { tr("memory.wired") }
        public static var compressed: String { tr("memory.compressed") }
        public static var cached: String { tr("memory.cached") }
        public static var free: String { tr("memory.free") }
        public static var swap: String { tr("memory.swap") }
        public static func usedOfTotal(_ used: String, _ total: String) -> String {
            tr("memory.usedOfTotal", used, total)
        }
    }

    public enum Network {
        public static var download: String { tr("network.download") }
        public static var upload: String { tr("network.upload") }
        public static func totalSinceBoot(down: String, up: String) -> String {
            tr("network.totalSinceBoot", down, up)
        }
    }

    public enum Disk {
        public static var read: String { tr("disk.read") }
        public static var write: String { tr("disk.write") }
        public static var readShort: String { tr("disk.readShort") }
        public static var writeShort: String { tr("disk.writeShort") }
        public static var used: String { tr("disk.used") }
        public static func free(_ amount: String) -> String { tr("disk.free", amount) }
        public static func freeOfTotal(_ free: String, _ total: String) -> String {
            tr("disk.freeOfTotal", free, total)
        }
    }

    public enum Unit {
        public static func perSecond(_ amount: String) -> String { tr("unit.perSecond", amount) }
    }

    public enum Info {
        public static var chip: String { tr("info.chip") }
        public static var model: String { tr("info.model") }
        public static var cores: String { tr("info.cores") }
        public static var memory: String { tr("info.memory") }
        public static var macOS: String { tr("info.macOS") }
        public static var uptime: String { tr("info.uptime") }
        public static var thermal: String { tr("info.thermal") }
        public static var lookoutMemory: String { tr("info.lookoutMemory") }
        public static func coresValue(performance: Int, efficiency: Int) -> String {
            tr("info.coresValue", performance, efficiency)
        }
    }

    public enum Thermal {
        public static var nominal: String { tr("thermal.nominal") }
        public static var fair: String { tr("thermal.fair") }
        public static var serious: String { tr("thermal.serious") }
        public static var critical: String { tr("thermal.critical") }
    }

    public enum Settings {
        public static var tabGeneral: String { tr("settings.tab.general") }
        public static var appearance: String { tr("settings.appearance") }
        public static var appearanceSystem: String { tr("settings.appearance.system") }
        public static var appearanceLight: String { tr("settings.appearance.light") }
        public static var appearanceDark: String { tr("settings.appearance.dark") }
        public static var monitoring: String { tr("settings.monitoring") }
        public static var refreshInterval: String { tr("settings.refreshInterval") }
        public static var temperatureUnit: String { tr("settings.temperatureUnit") }
        public static var celsius: String { tr("settings.temperatureUnit.celsius") }
        public static var fahrenheit: String { tr("settings.temperatureUnit.fahrenheit") }
        public static var refreshIntervalFooter: String { tr("settings.refreshInterval.footer") }
        public static var language: String { tr("settings.language") }
        public static var languageFooter: String { tr("settings.language.footer") }
        public static var openAtLogin: String { tr("settings.openAtLogin") }
        public static var openAtLoginFooter: String { tr("settings.openAtLogin.footer") }
        public static var openAtLoginApproval: String { tr("settings.openAtLogin.approval") }
        public static func seconds(_ value: Int) -> String { tr("settings.refreshInterval.seconds", value) }
    }

    public enum MenuBar {
        public static var collapse: String { tr("menuBar.collapse") }
        public static var collapseCaption: String { tr("menuBar.collapseCaption") }
        public static var items: String { tr("menuBar.items") }
        public static var collapseFooter: String { tr("menuBar.collapseFooter") }
        public static var autoCollapse: String { tr("menuBar.autoCollapse") }
        public static var never: String { tr("menuBar.never") }
        public static var howTo: String { tr("menuBar.howTo") }
        public static var howToSteps: String { tr("menuBar.howToSteps") }
        public static var show: String { tr("menuBar.show") }
        public static var hide: String { tr("menuBar.hide") }
        public static var divider: String { tr("menuBar.divider") }
    }

    public enum StatusItem {
        public static var title: String { tr("statusItem.title") }
        public static var show: String { tr("statusItem.show") }
        public static var footer: String { tr("statusItem.footer") }
        public static var footerGrouped: String { tr("statusItem.footerGrouped") }
        public static var layout: String { tr("statusItem.layout") }
        public static var layoutGrouped: String { tr("statusItem.layout.grouped") }
        public static var layoutSeparate: String { tr("statusItem.layout.separate") }
        public static var layoutFooterGrouped: String { tr("statusItem.layout.footerGrouped") }
        public static var layoutFooterSeparate: String { tr("statusItem.layout.footerSeparate") }
        public static var gap: String { tr("statusItem.gap") }
        public static var textSize: String { tr("statusItem.textSize") }
        public static var textSizeAutomatic: String { tr("statusItem.textSize.automatic") }
        public static var preview: String { tr("statusItem.preview") }
        public static var content: String { tr("statusItem.content") }
        public static var showLabel: String { tr("statusItem.showLabel") }
        public static var showNumber: String { tr("statusItem.showNumber") }
        public static var visualization: String { tr("statusItem.visualization") }
        public static var vizNone: String { tr("statusItem.viz.none") }
        public static var vizRing: String { tr("statusItem.viz.ring") }
        public static var vizGraph: String { tr("statusItem.viz.graph") }
        public static var vizBars: String { tr("statusItem.viz.bars") }
        public static var vizPie: String { tr("statusItem.viz.pie") }
        public static var colors: String { tr("statusItem.colors") }
        public static var numberColor: String { tr("statusItem.numberColor") }
        public static var visualizationColor: String { tr("statusItem.visualizationColor") }
        public static var defaultColor: String { tr("statusItem.defaultColor") }
        public static var useDefault: String { tr("statusItem.useDefault") }
        public static var spacing: String { tr("statusItem.spacing") }
        public static var partSpacing: String { tr("statusItem.partSpacing") }
        public static var swapLimit: String { tr("statusItem.swapLimit") }
        public static var memoryColor: String { tr("statusItem.memoryColor") }
        public static var followsTemperature: String { tr("statusItem.followsTemperature") }
        public static var followsTemperatureFooter: String { tr("statusItem.followsTemperatureFooter") }
        public static var downloadColor: String { tr("statusItem.downloadColor") }
        public static var uploadColor: String { tr("statusItem.uploadColor") }
        public static var readColor: String { tr("statusItem.readColor") }
        public static var writeColor: String { tr("statusItem.writeColor") }
        public static var swapColor: String { tr("statusItem.swapColor") }
        public static var swapOverlapColor: String { tr("statusItem.swapOverlapColor") }
        public static var swapLimitFooter: String { tr("statusItem.swapLimitFooter") }
        public static var gigabytes: String { tr("statusItem.gigabytes") }
        public static var leadingMargin: String { tr("statusItem.leadingMargin") }
        public static var trailingMargin: String { tr("statusItem.trailingMargin") }
        public static var threshold: String { tr("statusItem.threshold") }
        public static var warnAbove: String { tr("statusItem.warnAbove") }
        public static var thresholdValue: String { tr("statusItem.thresholdValue") }
        public static var warningColor: String { tr("statusItem.warningColor") }
        public static var thresholdFooter: String { tr("statusItem.thresholdFooter") }
        public static var reset: String { tr("statusItem.reset") }
        public static var labelCPU: String { tr("statusItem.label.cpu") }
        public static var labelMemory: String { tr("statusItem.label.memory") }
        public static var labelNetwork: String { tr("statusItem.label.network") }
        public static var labelDiskActivity: String { tr("statusItem.label.diskActivity") }
        public static var labelDiskSpace: String { tr("statusItem.label.diskSpace") }
        public static var labelChipTemperature: String { tr("statusItem.label.chipTemperature") }
        public static var labelSSDTemperature: String { tr("statusItem.label.ssdTemperature") }
        public static var labelBatteryTemperature: String { tr("statusItem.label.batteryTemperature") }
        public static var display: String { tr("statusItem.display") }
        public static var size: String { tr("statusItem.size") }
        public static var sizeSmall: String { tr("statusItem.size.small") }
        public static var sizeMedium: String { tr("statusItem.size.medium") }
        public static var sizeLarge: String { tr("statusItem.size.large") }
        public static var hover: String { tr("statusItem.hover") }
        public static var hoverNone: String { tr("statusItem.hover.none") }
        public static var hoverTooltip: String { tr("statusItem.hover.tooltip") }
        public static var hoverCard: String { tr("statusItem.hover.card") }
        public static var addItem: String { tr("statusItem.addItem") }
        public static var removeItem: String { tr("statusItem.removeItem") }
        public static var noItems: String { tr("statusItem.noItems") }
        public static var thresholdFooterRate: String { tr("statusItem.thresholdFooterRate") }
        public static var thresholdFooterTemperature: String { tr("statusItem.thresholdFooterTemperature") }
        public static var minimum: String { tr("statusItem.minimum") }
        public static var maximum: String { tr("statusItem.maximum") }
        /// A °C reading in the user's temperature unit, as a whole number with "°".
        public static func temperature(_ celsius: Double) -> String {
            tr("statusItem.celsius", Int(TemperatureUnit.current.value(celsius).rounded()))
        }
        public static func points(_ value: Int) -> String { tr("statusItem.points", value) }
    }

    public enum Panel {
        public static var temperatures: String { tr("panel.temperatures") }
        public static var chip: String { tr("panel.chip") }
        public static var ssd: String { tr("panel.ssd") }
        public static var battery: String { tr("panel.battery") }
        public static func charging(_ level: String) -> String { tr("panel.charging", level) }
        public static var openDashboard: String { tr("panel.openDashboard") }
        public static var settings: String { tr("panel.settings") }
        public static var quit: String { tr("panel.quit") }
    }

    public enum Section {
        public static var home: String { tr("section.home") }
        public static var system: String { tr("section.system") }
        public static var scroll: String { tr("section.scroll") }
        public static var menuBar: String { tr("section.menuBar") }
        public static var island: String { tr("section.island") }
        public static var diskUsage: String { tr("section.diskUsage") }
        public static var settings: String { tr("section.settings") }
        public static var systemDescription: String { tr("section.system.description") }
        public static var scrollDescription: String { tr("section.scroll.description") }
        public static var menuBarDescription: String { tr("section.menuBar.description") }
        public static var islandDescription: String { tr("section.island.description") }
        public static var diskUsageDescription: String { tr("section.diskUsage.description") }
    }
}

extension ProcessInfo.ThermalState {
    public var title: String {
        switch self {
        case .nominal: L10n.Thermal.nominal
        case .fair: L10n.Thermal.fair
        case .serious: L10n.Thermal.serious
        case .critical: L10n.Thermal.critical
        @unknown default: L10n.Thermal.nominal
        }
    }
}
