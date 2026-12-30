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
        public static var notInstalled: String { tr("sidebar.notInstalled") }
    }

    public enum Common {
        public static var comingSoon: String { tr("common.comingSoon") }
        public static var open: String { tr("common.open") }
    }

    public enum Install {
        public static func title(_ feature: String) -> String { tr("install.title", feature) }
        public static func add(_ feature: String) -> String { tr("install.add", feature) }
        public static func remove(_ feature: String) -> String { tr("install.remove", feature) }
        public static func removeTitle(_ feature: String) -> String { tr("install.remove.title", feature) }
        public static var removeDetail: String { tr("install.remove.detail") }
        public static var removeConfirm: String { tr("install.remove.confirm") }
        public static var errorNotWritable: String { tr("install.error.notWritable") }
    }

    public enum Welcome {
        public static var title: String { tr("welcome.title") }
        public static var body: String { tr("welcome.body") }
        public static func detail(_ feature: String) -> String { tr("welcome.\(feature)") }
        public static func add(_ count: Int) -> String {
            count == 1 ? tr("welcome.addOne") : tr("welcome.addMany", count)
        }
        public static var next: String { tr("welcome.continue") }
        public static var notNow: String { tr("welcome.notNow") }
    }

    public enum Removal {
        public static var trashedTitle: String { tr("removal.trashed.title") }
        /// "Menu Bar, Scroll and Notch are part of it and stop too."
        public static func takesAlong(_ names: [String]) -> String {
            names.count > 1 ? tr("removal.trashed.detail", list(names)) : tr("removal.trashed.detail.one", list(names))
        }
        /// "Menu Bar, Scroll and Notch"
        fileprivate static func list(_ names: [String]) -> String {
            guard names.count > 1, let last = names.last else { return names.first ?? "" }
            return tr("removal.list", names.dropLast().joined(separator: ", "), last)
        }
        public static var uninstallAll: String { tr("removal.uninstallAll") }
        public static var putBack: String { tr("removal.putBack") }
        public static var confirmTitle: String { tr("removal.confirm.title") }
        public static var confirmDetail: String { tr("removal.confirm.detail") }
        public static var alsoData: String { tr("removal.alsoData") }
        public static var uninstall: String { tr("removal.uninstall") }
        public static var uninstalling: String { tr("removal.uninstalling") }
        public static var cancel: String { tr("removal.cancel") }
        public static var done: String { tr("removal.done") }
        public static var dataKept: String { tr("removal.done.dataKept") }
        public static var dataTrashed: String { tr("removal.done.dataTrashed") }
        public static var notDone: String { tr("removal.notDone") }
        public static func notDoneDetail(_ app: String) -> String { tr("removal.notDone.detail", app) }
        public static var back: String { tr("removal.back") }
        public static var backDetail: String { tr("removal.back.detail") }
        public static var notBack: String { tr("removal.notBack") }
        public static var notBackDetail: String { tr("removal.notBack.detail") }
        public static var section: String { tr("removal.section") }
        public static func sectionDetail(_ names: [String]) -> String { tr("removal.section.detail", list(names)) }
        public static var openConfirm: String { tr("removal.openConfirm") }
        public static var homebrew: String { tr("removal.homebrew") }
        public static func homebrewDetail(_ command: String) -> String { tr("removal.homebrew.detail", command) }
        public static var copy: String { tr("removal.copy") }
        public static var close: String { tr("removal.close") }
    }

    public enum About {
        public static var title: String { tr("about.title") }
        public static var tagline: String { tr("about.tagline") }
        public static var madeBy: String { tr("about.madeBy") }
        public static var checkForUpdates: String { tr("about.checkForUpdates") }
        public static var sendFeedback: String { tr("about.sendFeedback") }
        public static var feedbackSubject: String { tr("about.feedbackSubject") }
        public static var releaseNotes: String { tr("about.releaseNotes") }
        public static var sourceCode: String { tr("about.sourceCode") }
        public static var license: String { tr("about.license") }
        public static var details: String { tr("about.details") }
        public static var copyDetails: String { tr("about.copyDetails") }
        public static var privacy: String { tr("about.privacy") }
        public static var acknowledgements: String { tr("about.acknowledgements") }
        public static var swiftTerm: String { tr("about.swiftTerm") }
        public static var voiceModels: String { tr("about.voiceModels") }
        public static var viewLicense: String { tr("about.viewLicense") }
        public static var copyright: String { tr("about.copyright") }
        public static var done: String { tr("about.done") }
    }

    public enum Updates {
        public static var title: String { tr("updates.title") }
        public static func available(_ version: String) -> String { tr("updates.available", version) }
        public static func availableShort(_ version: String) -> String { tr("updates.availableShort", version) }
        public static var whatsNew: String { tr("updates.whatsNew") }
        public static var update: String { tr("updates.update") }
        public static var downloading: String { tr("updates.downloading") }
        public static var restarting: String { tr("updates.restarting") }
        public static func updated(_ version: String) -> String { tr("updates.updated", version) }
        public static var failed: String { tr("updates.failed") }
        public static var tryAgain: String { tr("updates.tryAgain") }
        public static var errorNotAuthentic: String { tr("updates.error.notAuthentic") }
        public static var errorDownload: String { tr("updates.error.download") }
        public static var errorNotWritable: String { tr("updates.error.notWritable") }
        public static func errorStillRunning(_ app: String) -> String { tr("updates.error.stillRunning", app) }
        public static var errorInstall: String { tr("updates.error.install") }
        public static func version(_ version: String) -> String { tr("updates.version", version) }
        public static var checkNow: String { tr("updates.checkNow") }
        public static var checking: String { tr("updates.checking") }
        public static var upToDate: String { tr("updates.upToDate") }
        public static var checkFailed: String { tr("updates.checkFailed") }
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

    public enum Android {
        public static var noPhone: String { tr("android.none") }
        public static var noPhoneDetail: String { tr("android.none.detail") }
        public static var locked: String { tr("android.locked") }
        public static var lockedDetail: String { tr("android.locked.detail") }
        public static var inUseDetail: String { tr("android.inUse.detail") }
        public static func used(_ used: String, _ total: String) -> String { tr("android.used", used, total) }
        public static var open: String { tr("android.open") }
        public static var eject: String { tr("android.eject") }
        public static var ejectFailed: String { tr("android.eject.failed") }
        public static var mountFailed: String { tr("android.mount.failed") }
        public static var tryAgain: String { tr("android.tryAgain") }
        public static var showInFinder: String { tr("android.showInFinder") }
        public static var showInFinderDetail: String { tr("android.showInFinder.detail") }
        public static var startAtLoginCaption: String { tr("android.startAtLogin.caption") }
        public static var unsentAlert: String { tr("android.unsent.alert") }
        public static var unsentShort: String { tr("android.unsent.short") }
        public static func unsentOne(_ name: String) -> String { tr("android.unsent.one", name) }
        public static func unsentMany(_ count: Int) -> String { tr("android.unsent.many", count.formatted()) }
        public static var unsentFull: String { tr("android.unsent.full") }
        public static var unsentDisconnected: String { tr("android.unsent.disconnected") }
        public static var unsentRefused: String { tr("android.unsent.refused") }
        public static func keptOne(_ name: String) -> String { tr("android.kept.one", name) }
        public static func keptMany(_ count: Int) -> String { tr("android.kept.many", count.formatted()) }
        public static var keptDetailOne: String { tr("android.kept.detail.one") }
        public static var keptDetailMany: String { tr("android.kept.detail.many") }
        public static func keptInDownloads(_ folder: String) -> String { tr("android.kept.downloads", folder) }
        public static func keptInHome(_ folder: String) -> String { tr("android.kept.home", folder) }
        public static func lostOne(_ name: String) -> String { tr("android.lost.one", name) }
        public static func lostMany(_ count: Int) -> String { tr("android.lost.many", count.formatted()) }
        public static func lostDetail(_ count: Int) -> String { tr("android.lost.detail", count.formatted()) }
        public static var show: String { tr("android.show") }
        public static var close: String { tr("android.close") }
        public static var dismiss: String { tr("android.dismiss") }
        public static var connect: String { tr("android.connect") }
        public static var connectDetail: String { tr("android.connect.detail") }
        public static var connectCode: String { tr("android.connect.code") }
        public static var paired: String { tr("android.paired") }
        public static var unpair: String { tr("android.unpair") }
        public static var fromPhone: String { tr("android.fromPhone") }
        public static var fromPhoneDetail: String { tr("android.fromPhone.detail") }
        public static func arrivedMany(_ count: Int) -> String { tr("android.arrived.many", count.formatted()) }
        public static func arrivedFrom(_ phone: String) -> String { tr("android.arrived.from", phone) }
        public static var arrivedShort: String { tr("android.arrived.short") }
        public static var textArrived: String { tr("android.text") }
        public static var textArrivedShort: String { tr("android.text.short") }
        public static var screenPin: String { tr("android.screen.pin") }
        public static var screenSave: String { tr("android.screen.save") }
        public static var screenWaiting: String { tr("android.screen.waiting") }
        public static var sendDrop: String { tr("android.send.drop") }
        public static var sendDropDetail: String { tr("android.send.drop.detail") }
        public static var sendChoose: String { tr("android.send.choose") }
        public static var sendClipboard: String { tr("android.send.clipboard") }
        public static var sendText: String { tr("android.send.text") }
        public static var sendWaiting: String { tr("android.send.waiting") }
        public static func sendGiving(_ percent: Int) -> String { tr("android.send.giving", percent.formatted()) }
        public static var sendCancel: String { tr("android.send.cancel") }
        public static var sendNoText: String { tr("android.send.noText") }
        public static var sendFolder: String { tr("android.send.folder") }
        public static func sendFailed(_ name: String) -> String { tr("android.send.failed", name) }
    }

    public enum Voice {
        public static var stepMicrophone: String { tr("voice.step.microphone") }
        public static var stepMicrophoneDetail: String { tr("voice.step.microphone.detail") }
        public static var stepMicrophoneDenied: String { tr("voice.step.microphone.denied") }
        public static var allow: String { tr("voice.allow") }
        public static var openSettings: String { tr("voice.openSettings") }
        public static var stepDriver: String { tr("voice.step.driver") }
        public static var stepDriverDetail: String { tr("voice.step.driver.detail") }
        public static var stepDriverOutdated: String { tr("voice.step.driver.outdated") }
        public static var install: String { tr("voice.install") }
        public static var update: String { tr("voice.update") }
        public static var driverInstallPrompt: String { tr("voice.driver.installPrompt") }
        public static var driverRemovePrompt: String { tr("voice.driver.removePrompt") }
        public static var driverFailed: String { tr("voice.driver.failed") }
        public static var yourVoice: String { tr("voice.yourVoice") }
        public static var yourVoiceMissing: String { tr("voice.yourVoice.missing") }
        public static var yourVoiceSaved: String { tr("voice.yourVoice.saved") }
        public static var yourVoiceFewTones: String { tr("voice.yourVoice.fewTones") }
        public static var recordingPause: String { tr("voice.recording.pause") }
        public static var skipTone: String { tr("voice.tone.skip") }
        public static var toneGood: String { tr("voice.tone.good") }
        public static var toneTooLow: String { tr("voice.tone.tooLow") }
        public static var toneTooHigh: String { tr("voice.tone.tooHigh") }
        public static var toneYou: String { tr("voice.tone.you") }
        public static var toneNormal: String { tr("voice.tone.normal") }
        public static var toneHigher: String { tr("voice.tone.higher") }
        public static var toneHigh: String { tr("voice.tone.high") }
        public static var toneLower: String { tr("voice.tone.lower") }
        public static var toneNormalPrompt: String { tr("voice.tone.normal.prompt") }
        public static var toneHigherPrompt: String { tr("voice.tone.higher.prompt") }
        public static var toneHighPrompt: String { tr("voice.tone.high.prompt") }
        public static var toneLowerPrompt: String { tr("voice.tone.lower.prompt") }
        public static var toneNormalHint: String { tr("voice.tone.normal.hint") }
        public static var toneHigherHint: String { tr("voice.tone.higher.hint") }
        public static var toneHighHint: String { tr("voice.tone.high.hint") }
        public static var toneLowerHint: String { tr("voice.tone.lower.hint") }
        public static func toneCount(_ now: Int, _ all: Int) -> String { tr("voice.tone.count", String(now), String(all)) }
        public static var deleteVoice: String { tr("voice.deleteVoice") }
        public static var deleteVoiceTitle: String { tr("voice.deleteVoice.title") }
        public static var deleteVoiceDetail: String { tr("voice.deleteVoice.detail") }
        public static var deleteVoiceConfirm: String { tr("voice.deleteVoice.confirm") }
        public static var record: String { tr("voice.record") }
        public static var recordAgain: String { tr("voice.recordAgain") }
        public static var cancel: String { tr("voice.cancel") }
        public static var idle: String { tr("voice.state.idle") }
        public static var quiet: String { tr("voice.state.quiet") }
        public static var passing: String { tr("voice.state.passing") }
        public static var everyone: String { tr("voice.state.everyone") }
        public static var muted: String { tr("voice.state.muted") }
        public static var test: String { tr("voice.test") }
        public static var stopTest: String { tr("voice.stopTest") }
        public static var playAgain: String { tr("voice.playAgain") }
        public static var playing: String { tr("voice.state.playing") }
        public static var testCaption: String { tr("voice.test.caption") }
        public static var spectrum: String { tr("voice.spectrum") }
        public static var spectrumStart: String { tr("voice.spectrum.start") }
        public static var spectrumEnd: String { tr("voice.spectrum.end") }
        public static var savedVoice: String { tr("voice.savedVoice") }
        public static var heardNow: String { tr("voice.heardNow") }
        public static var match: String { tr("voice.match") }
        public static func limit(_ share: String) -> String { tr("voice.limit", share) }
        public static var hint: String { tr("voice.hint") }
        public static var microphone: String { tr("voice.microphone") }
        public static var microphoneAuto: String { tr("voice.microphone.auto") }
        public static var onlyMyVoice: String { tr("voice.onlyMyVoice") }
        public static var onlyMyVoiceCaption: String { tr("voice.onlyMyVoice.caption") }
        public static var reduceNoise: String { tr("voice.reduceNoise") }
        public static var noiseStrength: String { tr("voice.noiseStrength") }
        public static var noiseStrengthCaption: String { tr("voice.noiseStrength.caption") }
        public static var reduceNoiseCaption: String { tr("voice.reduceNoise.caption") }
        public static var matching: String { tr("voice.matching") }
        public static var relaxed: String { tr("voice.matching.relaxed") }
        public static var strict: String { tr("voice.matching.strict") }
        public static var reset: String { tr("voice.matching.reset") }
        public static var matchingCaption: String { tr("voice.matching.caption") }
        public static var startAtLoginCaption: String { tr("voice.startAtLogin.caption") }
        public static var problemNoMicrophone: String { tr("voice.problem.noMicrophone") }
        public static var problemModels: String { tr("voice.problem.models") }
        public static var uninstall: String { tr("voice.uninstall") }
        public static var uninstallCaption: String { tr("voice.uninstall.caption") }
        public static var uninstallButton: String { tr("voice.uninstall.button") }
        public static var uninstallTitle: String { tr("voice.uninstall.title") }
        public static var uninstallDetail: String { tr("voice.uninstall.detail") }
        public static var uninstallConfirm: String { tr("voice.uninstall.confirm") }
        public static var uninstallFailed: String { tr("voice.uninstall.failed") }
    }

    /// Battery, heat, CPU, memory and disk alerts on the notch.
    public enum Present {
        public static var title: String { tr("present.title") }
        public static var caption: String { tr("present.caption") }
        public static var start: String { tr("present.start") }
        public static var pen: String { tr("present.pen") }
        public static var highlighter: String { tr("present.highlighter") }
        public static var arrow: String { tr("present.arrow") }
        public static var box: String { tr("present.box") }
        public static var red: String { tr("present.red") }
        public static var orange: String { tr("present.orange") }
        public static var blue: String { tr("present.blue") }
        public static var ring: String { tr("present.ring") }
        public static var spotlight: String { tr("present.spotlight") }
        public static var zoom: String { tr("present.zoom") }
        public static var undo: String { tr("present.undo") }
        public static var clear: String { tr("present.clear") }
        public static var done: String { tr("present.done") }
        public static var zoomPermission: String { tr("present.zoomPermission") }
    }

    /// Records the screen, a window or an area, from the notch.
    public enum Recorder {
        public static var title: String { tr("recorder.title") }
        public static var caption: String { tr("recorder.caption") }
        public static var source: String { tr("recorder.source") }
        public static var area: String { tr("recorder.area") }
        public static var window: String { tr("recorder.window") }
        public static var screen: String { tr("recorder.screen") }
        public static var quality: String { tr("recorder.quality") }
        public static var macSound: String { tr("recorder.macSound") }
        public static var microphone: String { tr("recorder.microphone") }
        public static var small: String { tr("recorder.small") }
        public static var high: String { tr("recorder.high") }
        public static var howTo: String { tr("recorder.howTo") }
        public static var start: String { tr("recorder.start") }
        public static var areaHint: String { tr("recorder.area.hint") }
        public static var windowHint: String { tr("recorder.window.hint") }
        public static var noWindows: String { tr("recorder.window.none") }
        public static var stop: String { tr("recorder.stop") }
        public static var permission: String { tr("recorder.permission") }
        public static var allow: String { tr("recorder.allow") }
        public static var reopen: String { tr("recorder.reopen") }
        public static var reopenDetail: String { tr("recorder.reopen.detail") }
        public static var failed: String { tr("recorder.failed") }
        public static var failedDetail: String { tr("recorder.failedDetail") }
    }

    public enum Alerts {
        public static var page: String { tr("alerts.page") }
        public static var display: String { tr("alerts.display") }
        public static var displayCaption: String { tr("alerts.display.caption") }
        public static var showAs: String { tr("alerts.showAs") }
        public static var stylePill: String { tr("alerts.style.pill") }
        public static var styleCard: String { tr("alerts.style.card") }
        public static var lightEdge: String { tr("alerts.lightEdge") }
        public static var showFor: String { tr("alerts.showFor") }
        public static func seconds(_ value: Int) -> String { tr("alerts.seconds", value) }
        public static func percent(_ value: Int) -> String { tr("alerts.percent", value) }
        public static func gigabytes(_ value: Int) -> String { tr("alerts.gigabytes", value) }
        public static var battery: String { tr("alerts.battery") }
        public static var timerSection: String { tr("alerts.timer.section") }
        public static var timerDone: String { tr("alerts.timer.done") }
        public static var timerCaption: String { tr("alerts.timer.caption") }
        public static var timerRepeat: String { tr("alerts.timer.repeat") }
        public static var awakeEnded: String { tr("alerts.awake.ended") }
        public static var awakeEndedShort: String { tr("alerts.awake.ended.short") }
        public static var awakeDetail: String { tr("alerts.awake.detail") }
        public static var awakeCaption: String { tr("alerts.awake.caption") }
        public static var dismiss: String { tr("alerts.dismiss") }
        public static var timesUp: String { tr("alerts.timesUp") }
        public static var batteryLow: String { tr("alerts.batteryLow") }
        public static var batteryLowCaption: String { tr("alerts.batteryLow.caption") }
        public static var levels: String { tr("alerts.levels") }
        public static var addLevel: String { tr("alerts.addLevel") }
        public static var removeLevel: String { tr("alerts.removeLevel") }
        public static var charger: String { tr("alerts.charger") }
        public static var chargerCaption: String { tr("alerts.charger.caption") }
        public static var charged: String { tr("alerts.charged") }
        public static var chargedCaption: String { tr("alerts.charged.caption") }
        public static var system: String { tr("alerts.system") }
        public static var hot: String { tr("alerts.hot") }
        public static var hotCaption: String { tr("alerts.hot.caption") }
        public static var cpu: String { tr("alerts.cpu") }
        public static func cpuCaption(_ percent: Int) -> String { tr("alerts.cpu.caption", percent) }
        public static var cpuThreshold: String { tr("alerts.cpu.threshold") }
        public static var memory: String { tr("alerts.memory") }
        public static var memoryCaption: String { tr("alerts.memory.caption") }
        public static var disk: String { tr("alerts.disk") }
        public static func diskCaption(_ gigabytes: Int) -> String { tr("alerts.disk.caption", gigabytes) }
        public static var diskThreshold: String { tr("alerts.disk.threshold") }

        public static var suspicious: String { tr("alerts.suspicious") }
        public static var suspiciousShort: String { tr("alerts.suspicious.short") }
        public static func suspiciousDetail(_ app: String, _ server: String) -> String { tr("alerts.suspicious.detail", app, server) }
        public static var show: String { tr("alerts.show") }
        public static var others: String { tr("alerts.others") }
        public static var othersAllow: String { tr("alerts.others.allow") }
        public static var othersCaption: String { tr("alerts.others.caption") }

        // What the alerts themselves say.
        public static var charging: String { tr("alerts.charging") }
        public static var onBattery: String { tr("alerts.onBattery") }
        public static func timeLeft(_ time: String) -> String { tr("alerts.timeLeft", time) }
        public static func fullIn(_ time: String) -> String { tr("alerts.fullIn", time) }
        public static var fullyCharged: String { tr("alerts.fullyCharged") }
        public static var hotValue: String { tr("alerts.hot.value") }
        public static var hotSerious: String { tr("alerts.hot.serious") }
        public static var hotCritical: String { tr("alerts.hot.critical") }
        public static func cpuApp(_ app: String) -> String { tr("alerts.cpu.app", app) }
        public static var cpuNoApp: String { tr("alerts.cpu.noApp") }
        public static var memoryValue: String { tr("alerts.memory.value") }
        public static var memoryDetail: String { tr("alerts.memory.detail") }
        public static func diskFree(_ volume: String) -> String { tr("alerts.disk.free", volume) }
        public static func hoursMinutes(_ hours: Int, _ minutes: Int) -> String { tr("alerts.hoursMinutes", hours, minutes) }
        public static func minutes(_ value: Int) -> String { tr("alerts.minutes", value) }
        public static func compactHoursMinutes(_ hours: Int, _ minutes: Int) -> String { tr("alerts.compactHoursMinutes", hours, minutes) }
        public static func compactMinutes(_ value: Int) -> String { tr("alerts.compactMinutes", value) }
    }

    public enum Island {
        public static var pageAppearance: String { tr("island.page.appearance") }
        public static var pageContent: String { tr("island.page.content") }
        public static var pageBehavior: String { tr("island.page.behavior") }
        public static var position: String { tr("island.position") }
        public static var positionHint: String { tr("island.position.hint") }
        public static var center: String { tr("island.position.center") }
        /// "30% to the left"
        public static func position(_ percent: Int) -> String {
            percent == 0 ? center : tr(percent < 0 ? "island.position.left" : "island.position.right", abs(percent))
        }
        public static var tryIt: String { tr("island.tryIt") }
        public static var tryAnimation: String { tr("island.tryAnimation") }
        public static var tryAnimationCaption: String { tr("island.tryAnimation.caption") }
        public static var helperNotRunning: String { tr("island.helperNotRunning") }
        public static var shape: String { tr("island.shape") }
        public static var matchNotch: String { tr("island.matchNotch") }
        public static var matchNotchCaption: String { tr("island.matchNotch.caption") }
        public static var width: String { tr("island.width") }
        public static var height: String { tr("island.height") }
        public static var bottomRadius: String { tr("island.bottomRadius") }
        public static var color: String { tr("island.color") }
        public static var resetColor: String { tr("island.resetColor") }
        public static var animation: String { tr("island.animation") }
        public static var animationStyle: String { tr("island.animation.style") }
        public static var animationGrow: String { tr("island.animation.grow") }
        public static var animationFade: String { tr("island.animation.fade") }
        public static var animationZoom: String { tr("island.animation.zoom") }
        public static var zoomStart: String { tr("island.zoomStart") }
        public static var zoomStartNotch: String { tr("island.zoomStart.notch") }
        public static var zoomStartDot: String { tr("island.zoomStart.dot") }
        public static var curvedTop: String { tr("island.curvedTop") }
        public static var animationCaption: String { tr("island.animation.caption") }
        public static var light: String { tr("island.light") }
        public static var lightEnabled: String { tr("island.light.enabled") }
        public static var lightStyle: String { tr("island.light.style") }
        public static var lightSplit: String { tr("island.light.split") }
        public static var lightOrbit: String { tr("island.light.orbit") }
        public static var lightBottom: String { tr("island.light.bottom") }
        public static var lightShimmer: String { tr("island.light.shimmer") }
        public static var lightColor: String { tr("island.light.color") }
        public static var colorWhite: String { tr("island.light.white") }
        public static var colorRainbow: String { tr("island.light.rainbow") }
        public static var colorCustom: String { tr("island.light.custom") }
        public static var lightWidth: String { tr("island.light.width") }
        public static var tabs: String { tr("island.tabs") }
        public static var tabsCaption: String { tr("island.tabs.caption") }
        public static var tabTerminal: String { tr("island.tab.terminal") }
        public static var tabShelf: String { tr("island.tab.shelf") }
        public static var tabClipboard: String { tr("island.tab.clipboard") }
        public static var tabNote: String { tr("island.tab.note") }
        public static var moveUp: String { tr("island.moveUp") }
        public static var moveDown: String { tr("island.moveDown") }
        public static var terminal: String { tr("island.terminal") }
        public static var fontSize: String { tr("island.terminal.fontSize") }
        public static var window: String { tr("island.window") }
        public static var animationPace: String { tr("island.animation.pace") }
        public static func pace(_ value: Double) -> String { tr("island.animation.paceValue", value) }
        public static var windowWidth: String { tr("island.window.width") }
        public static var windowHeight: String { tr("island.window.height") }
        public static var windowCaption: String { tr("island.window.caption") }
        public static var resetSize: String { tr("island.window.reset") }
        public static var scrollback: String { tr("island.terminal.scrollback") }
        public static var scrollbackCaption: String { tr("island.terminal.scrollback.caption") }
        public static var opening: String { tr("island.opening") }
        public static var hoverDelay: String { tr("island.hoverDelay") }
        public static var closeOnFocusLoss: String { tr("island.closeOnFocusLoss") }
        public static var hotkey: String { tr("island.hotkey") }
        public static var hotkeyCaption: String { tr("island.hotkey.caption") }
        public static var startAtLoginCaption: String { tr("island.startAtLogin.caption") }
        public static var noNotch: String { tr("island.noNotch") }
        public static var triggerClick: String { tr("island.trigger.click") }
        public static var triggerHover: String { tr("island.trigger.hover") }
        public static var trigger: String { tr("island.trigger") }
        public static var screen: String { tr("island.screen") }
        public static var screenShowOn: String { tr("island.screen.showOn") }
        public static var screenNotched: String { tr("island.screen.notched") }
        public static var screenCursor: String { tr("island.screen.cursor") }
        public static var screenMain: String { tr("island.screen.main") }
        public static var screenCaption: String { tr("island.screen.caption") }
        public static var noNotchSetting: String { tr("island.noNotch.setting") }
        public static var noNotchMark: String { tr("island.noNotch.mark") }
        public static var noNotchHidden: String { tr("island.noNotch.hidden") }
        public static var noNotchHotkey: String { tr("island.noNotch.hotkey") }
        public static var enabled: String { tr("island.enabled") }
        public static var enabledCaption: String { tr("island.enabled.caption") }
        public static var hoverHint: String { tr("island.hoverHint") }
        public static var hoverHintCaption: String { tr("island.hoverHint.caption") }
        public static var permissionCalendar: String { tr("island.permission.calendar") }
        public static var permissionReminders: String { tr("island.permission.reminders") }
        public static var permissionAutomation: String { tr("island.permission.automation") }
        public static var permissionDesktop: String { tr("island.permission.desktop") }
        public static var permissionCamera: String { tr("island.permission.camera") }
        public static var buttons: String { tr("island.buttons") }
        public static var buttonsCaption: String { tr("island.buttons.caption") }
        public static var buttonKeepAwake: String { tr("island.button.keepAwake") }
        public static var buttonTimer: String { tr("island.button.timer") }
        public static var buttonStopwatch: String { tr("island.button.stopwatch") }
        public static var buttonClock: String { tr("island.button.clock") }
        public static var buttonKeepAwakeCaption: String { tr("island.button.keepAwake.caption") }
        public static var buttonTimerCaption: String { tr("island.button.timer.caption") }
        public static var buttonStopwatchCaption: String { tr("island.button.stopwatch.caption") }
        public static var buttonClockCaption: String { tr("island.button.clock.caption") }
        public static var buttonKeyboardLock: String { tr("island.button.keyboardLock") }
        public static var buttonKeyboardLockCaption: String { tr("island.button.keyboardLock.caption") }
        public static var keyboardLock: String { tr("island.keyboard.lock") }
        public static var keyboardUnlock: String { tr("island.keyboard.unlock") }
        public static var keyboardHowTo: String { tr("island.keyboard.howTo") }
        public static var keyboardNone: String { tr("island.keyboard.none") }
        public static var keyboardSystem: String { tr("island.keyboard.system") }
        public static var keyboardFailed: String { tr("island.keyboard.failed") }
        public static var tabSnippets: String { tr("island.tab.snippets") }
        public static var tabScreenshots: String { tr("island.tab.screenshots") }
        public static var tabAgenda: String { tr("island.tab.agenda") }
        public static var tabReminders: String { tr("island.tab.reminders") }
        public static var tabNowPlaying: String { tr("island.tab.nowPlaying") }
        public static var tabTerminalCaption: String { tr("island.tab.terminal.caption") }
        public static var tabShelfCaption: String { tr("island.tab.shelf.caption") }
        public static var tabNoteCaption: String { tr("island.tab.note.caption") }
        public static var tabClipboardCaption: String { tr("island.tab.clipboard.caption") }
        public static var tabSnippetsCaption: String { tr("island.tab.snippets.caption") }
        public static var tabScreenshotsCaption: String { tr("island.tab.screenshots.caption") }
        public static var tabAgendaCaption: String { tr("island.tab.agenda.caption") }
        public static var tabRemindersCaption: String { tr("island.tab.reminders.caption") }
        public static var tabNowPlayingCaption: String { tr("island.tab.nowPlaying.caption") }
        public static var tabMirror: String { tr("island.tab.mirror") }
        public static var tabMirrorCaption: String { tr("island.tab.mirror.caption") }
        public static var mirrorNoCamera: String { tr("island.mirror.noCamera") }
        public static var mirrorCamera: String { tr("island.mirror.camera") }
        public static var mirrorBuiltIn: String { tr("island.mirror.builtIn") }
        public static var mirrorCameraCaption: String { tr("island.mirror.camera.caption") }
        public static var timesHeader: String { tr("island.times.header") }
        public static var timesAdd: String { tr("island.times.add") }
        public static var timesField: String { tr("island.times.field") }
        public static var awakeWarning: String { tr("island.awakeWarning") }
        public static var awakeWarningOff: String { tr("island.awakeWarning.off") }
        public static var awakeWarningCaption: String { tr("island.awakeWarning.caption") }
        public static var awakeLid: String { tr("island.awakeLid") }
        public static var awakeLidWarning: String { tr("island.awakeLid.warning") }
        public static var awakeLidNoPower: String { tr("island.awakeLid.noPower") }
        public static var awakeLidPrompt: String { tr("island.awakeLid.prompt") }
        public static var awakeLidRestore: String { tr("island.awakeLid.restore") }
        public static func timesCaption(_ count: Int) -> String { tr("island.times.caption", count) }
        public static func timerTimesCaption(_ count: Int) -> String { tr("island.times.timer.caption", count) }
        public static var timesAmount: String { tr("island.times.amount") }
        public static var timesUnit: String { tr("island.times.unit") }
        public static var unitSeconds: String { tr("island.unit.seconds") }
        public static var unitMinutes: String { tr("island.unit.minutes") }
        public static var unitHours: String { tr("island.unit.hours") }
        public static func secondsShort(_ value: Int) -> String { tr("island.seconds.short", value) }
        public static var noTabs: String { tr("island.noTabs") }
        public static var shelfEmpty: String { tr("island.shelf.empty") }
        public static var shelfPinned: String { tr("island.shelf.pinned") }
        public static var shelfLoose: String { tr("island.shelf.loose") }
        public static var shelfPin: String { tr("island.shelf.pin") }
        public static var shelfUnpin: String { tr("island.shelf.unpin") }
        public static var clear: String { tr("island.clear") }
        public static var tabFeatures: String { tr("island.tab.features") }
        public static var tabFeaturesCaption: String { tr("island.tab.features.caption") }
        public static var sideLeft: String { tr("island.side.left") }
        public static var sideRight: String { tr("island.side.right") }
        public static var side: String { tr("island.side") }
        public static func tabLimit(_ total: Int, _ perSide: Int) -> String { tr("island.tabLimit", total, perSide) }
        public static var openClock: String { tr("island.openClock") }
        public static var featuresHeader: String { tr("island.features.header") }
        public static func placementCaption(_ total: Int, _ perSide: Int) -> String { tr("island.placement.caption", total, perSide) }
        public static var placementHint: String { tr("island.placement.hint") }
        public static var featuresOpened: String { tr("island.placement.featuresOpened") }
        public static var dropHere: String { tr("island.placement.dropHere") }
        public static var offFeatures: String { tr("island.placement.off") }
        public static var featuresInFeatures: String { tr("island.placement.featuresInFeatures") }
        public static var addFeaturesFirst: String { tr("island.placement.addFeaturesFirst") }
        public static func tabsFull(_ total: Int, _ perSide: Int) -> String { tr("island.placement.tabsFull", total, perSide) }
        public static func featureOn(_ name: String) -> String { tr("island.placement.on", name) }
        public static func featureOff(_ name: String) -> String { tr("island.placement.offOne", name) }
        public static var placeLeft: String { tr("island.place.left") }
        public static var placeRight: String { tr("island.place.right") }
        public static var placeFeatures: String { tr("island.place.features") }
        public static var placeOff: String { tr("island.place.off") }
        public static var moveTo: String { tr("island.moveTo") }
        public static var moveLeft: String { tr("island.moveTo.left") }
        public static var moveRight: String { tr("island.moveTo.right") }
        public static var moveFeatures: String { tr("island.moveTo.features") }
        public static var moveOff: String { tr("island.moveTo.off") }
        public static func featuresHolds(_ count: Int) -> String { tr("island.features.holds", count) }
        public static var noSettings: String { tr("island.noSettings") }
        public static var featuresColumns: String { tr("island.features.columns") }
        public static var shelfDrop: String { tr("island.shelf.drop") }
        public static var shelfKeep: String { tr("island.shelf.keep") }
        public static var shelfCopy: String { tr("island.shelf.copy") }
        public static var shelfMove: String { tr("island.shelf.move") }
        public static var shelfKeepCaption: String { tr("island.shelf.keep.caption") }
        public static var shelfCopyCaption: String { tr("island.shelf.copy.caption") }
        public static var shelfMoveCaption: String { tr("island.shelf.move.caption") }
        public static var dragTabsCaption: String { tr("island.dragTabs.caption") }
        public static var start: String { tr("island.start") }
        public static var turnOn: String { tr("island.turnOn") }
        public static var turnOff: String { tr("island.turnOff") }
        public static var untilOff: String { tr("island.untilOff") }
        public static var back: String { tr("island.back") }
        public static var showInFinder: String { tr("island.showInFinder") }
        public static var previous: String { tr("island.previous") }
        public static var next: String { tr("island.next") }
        public static var playPause: String { tr("island.playPause") }
        public static var custom: String { tr("island.custom") }
        public static var remove: String { tr("island.remove") }
        public static var notePlaceholder: String { tr("island.note.placeholder") }
        public static var clipboardEmpty: String { tr("island.clipboard.empty") }
        public static var snippetsEmpty: String { tr("island.snippets.empty") }
        public static var snippetsAdd: String { tr("island.snippets.add") }
        public static var copied: String { tr("island.copied") }
        public static var screenshotsEmpty: String { tr("island.screenshots.empty") }
        public static var agendaEmpty: String { tr("island.agenda.empty") }
        public static var join: String { tr("island.join") }
        public static var allDay: String { tr("island.allDay") }
        public static var remindersEmpty: String { tr("island.reminders.empty") }
        public static var reminderNew: String { tr("island.reminder.new") }
        public static var reminderWhen: String { tr("island.reminder.when") }
        public static var reminderNoDate: String { tr("island.reminder.noDate") }
        public static var reminderHour: String { tr("island.reminder.hour") }
        public static var reminderEvening: String { tr("island.reminder.evening") }
        public static var reminderTomorrow: String { tr("island.reminder.tomorrow") }
        public static var reminderWeek: String { tr("island.reminder.week") }
        public static var reminderChoose: String { tr("island.reminder.choose") }
        public static var reminderFailed: String { tr("island.reminder.failed") }
        public static var nowPlayingNothing: String { tr("island.nowPlaying.nothing") }
        public static var allowAccess: String { tr("island.allowAccess") }
        public static var accessDenied: String { tr("island.accessDenied") }
        public static var openSettings: String { tr("island.openSettings") }
        public static var timerPause: String { tr("island.timer.pause") }
        public static var timerResume: String { tr("island.timer.resume") }
        public static var timerCancel: String { tr("island.timer.cancel") }
        public static var stopwatchReset: String { tr("island.stopwatch.reset") }
        public static var on: String { tr("island.on") }
        public static var off: String { tr("island.off") }
        public static func minutes(_ value: Int) -> String { tr("island.minutes", value) }
        public static func needsPermission(_ what: String) -> String { tr("island.needsPermission", what) }
        public static func seconds(_ value: Double) -> String { tr("island.seconds", value) }
        public static func points(_ value: Double) -> String { tr("island.points", value) }
        public static func pointsFine(_ value: Double) -> String { tr("island.pointsFine", value) }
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

    public enum DiskWear {
        public static var health: String { tr("diskWear.health") }
        public static func worn(_ percent: Int) -> String { tr("diskWear.worn", percent) }
        public static var written: String { tr("diskWear.written") }
        public static var read: String { tr("diskWear.read") }
        public static var spare: String { tr("diskWear.spare") }
        public static var errors: String { tr("diskWear.errors") }
        public static var temperature: String { tr("diskWear.temperature") }
        public static var noHealth: String { tr("diskWear.noHealth") }
        public static var perDay: String { tr("diskWear.perDay") }
        public static var rest: String { tr("diskWear.rest") }
        public static var estimate: String { tr("diskWear.estimate") }
        public static var noHistory: String { tr("diskWear.noHistory") }
        public static func dayDetail(_ written: String, _ swap: String) -> String { tr("diskWear.dayDetail", written, swap) }
    }

    public enum Battery {
        public static var title: String { tr("battery.title") }
        public static var last24Hours: String { tr("battery.last24Hours") }
        public static var onBattery: String { tr("battery.onBattery") }
        public static var pluggedIn: String { tr("battery.pluggedIn") }
        public static var charging: String { tr("battery.charging") }
        public static var health: String { tr("battery.health") }
        public static var cycles: String { tr("battery.cycles") }
        public static var condition: String { tr("battery.condition") }
        public static var normal: String { tr("battery.normal") }
        public static var service: String { tr("battery.service") }
    }

    public enum TopApps {
        public static var cpu: String { tr("topApps.cpu") }
        public static var memory: String { tr("topApps.memory") }
        public static var network: String { tr("topApps.network") }
        public static var disk: String { tr("topApps.disk") }
        public static var battery: String { tr("topApps.battery") }
        public static var none: String { tr("topApps.none") }
        public static var memoryCaption: String { tr("topApps.memory.caption") }
        public static var diskCaption: String { tr("topApps.disk.caption") }
        public static var batteryCaption: String { tr("topApps.battery.caption") }
        public static func watts(_ amount: String) -> String { tr("topApps.watts", amount) }
    }

    public enum Cooling {
        public static var temperature: String { tr("cooling.temperature") }
        public static var temperatureAndFan: String { tr("cooling.temperatureAndFan") }
        public static var chip: String { tr("cooling.chip") }
        public static var ssd: String { tr("cooling.ssd") }
        public static var battery: String { tr("cooling.battery") }
        public static var off: String { tr("cooling.off") }
        public static var still: String { tr("cooling.still") }
        public static func rpm(_ speed: String) -> String { tr("cooling.rpm", speed) }
        public static func ofTop(_ share: String) -> String { tr("cooling.ofTop", share) }
    }

    public enum Disk {
        public static var read: String { tr("disk.read") }
        public static var write: String { tr("disk.write") }
        public static var readShort: String { tr("disk.readShort") }
        public static var writeShort: String { tr("disk.writeShort") }
        public static var used: String { tr("disk.used") }
        public static func usedAmount(_ amount: String) -> String { tr("disk.usedAmount", amount) }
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
        public static var guBoxMemory: String { tr("info.guBoxMemory") }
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

    public enum Agent {
        public static var access: String { tr("agent.access") }
        public static var off: String { tr("agent.off") }
        public static var onForNone: String { tr("agent.on.none") }
        public static func on(_ count: Int) -> String { count == 1 ? tr("agent.on.one") : tr("agent.on.many", count) }
        public static var agents: String { tr("agent.agents") }
        public static var add: String { tr("agent.add") }
        public static var remove: String { tr("agent.remove") }
        public static var added: String { tr("agent.added") }
        public static var notAdded: String { tr("agent.notAdded") }
        public static var notAddedCodex: String { tr("agent.notAdded.codex") }
        public static var otherCopy: String { tr("agent.otherCopy") }
        public static var failed: String { tr("agent.failed") }
        public static var others: String { tr("agent.others") }
        public static var othersDetail: String { tr("agent.othersDetail") }
        public static var copySetup: String { tr("agent.copySetup") }
        public static var copied: String { tr("agent.copied") }
        public static var inNotch: String { tr("agent.inNotch") }
        public static var addNotch: String { tr("agent.addNotch") }
        public static var readOnly: String { tr("agent.readOnly") }
        public static var alert: String { tr("agent.alert") }
        public static var alertDetail: String { tr("agent.alertDetail") }
        public static var question: String { tr("agent.question") }
        public static var questionDetail: String { tr("agent.questionDetail") }
        public static var shelf: String { tr("agent.shelf") }
        public static var shelfDetail: String { tr("agent.shelfDetail") }
        public static var awake: String { tr("agent.awake") }
        public static var awakeDetail: String { tr("agent.awakeDetail") }
        public static var figures: String { tr("agent.figures") }
        public static var figuresDetail: String { tr("agent.figuresDetail") }
        public static var disk: String { tr("agent.disk") }
        public static var diskDetail: String { tr("agent.diskDetail") }
        public static var connections: String { tr("agent.connections") }
        public static var connectionsDetail: String { tr("agent.connectionsDetail") }
    }

    public enum Cleaner {
        /// By the name of the kind or tool, such as "leftovers".
        public static func title(_ kind: String) -> String { tr("cleaner.\(kind)") }
        public static func detail(_ kind: String) -> String { tr("cleaner.\(kind).detail") }
        public static var intro: String { tr("cleaner.intro") }
        public static var scan: String { tr("cleaner.scan") }
        public static var scanAgain: String { tr("cleaner.scanAgain") }
        public static var scanning: String { tr("cleaner.scanning") }
        public static var showResults: String { tr("cleaner.showResults") }
        public static func found(_ size: String) -> String { tr("cleaner.found", size) }
        public static var nothing: String { tr("cleaner.nothing") }
        public static var noneChosen: String { tr("cleaner.chosen.none") }
        /// "2 of 6 chosen"
        public static func chosen(_ count: Int, _ all: Int) -> String { tr("cleaner.chosen", count, all) }
        public static var chooseNote: String { tr("cleaner.chooseNote") }
        public static var finderNote: String { tr("cleaner.finderNote") }
        public static func review(_ size: String) -> String { tr("cleaner.review", size) }
        public static var reviewTitle: String { tr("cleaner.review.title") }
        public static var canRestoreAll: String { tr("cleaner.canRestore.all") }
        /// By the name of the part, such as "caches".
        public static func part(_ part: String) -> String { tr("cleaner.part.\(part)") }
        public static func show(_ kind: String) -> String { tr("cleaner.show", kind) }
        /// "Open now, so left alone: Google and Codex (6.7 GB)"
        public static func inUse(_ names: [String], _ size: String) -> String { tr("cleaner.inUse", Removal.list(names), size) }
        public static var access: String { tr("cleaner.access") }
        public static var openSettings: String { tr("cleaner.openSettings") }
        public static var trashNote: String { tr("cleaner.trashNote") }
        public static var nothingSelected: String { tr("cleaner.nothingSelected") }
        public static func move(_ size: String) -> String { tr("cleaner.move", size) }
        public static var moving: String { tr("cleaner.moving") }
        public static func moved(_ size: String) -> String { tr("cleaner.moved", size) }
        public static func failed(_ names: [String]) -> String { tr("cleaner.failed", Removal.list(names)) }
        public static func list(_ names: [String]) -> String { Removal.list(names) }

        public static var back: String { tr("cleaner.back") }
        public static var backStep: String { tr("cleaner.back.step") }
        public static var search: String { tr("cleaner.search") }
        public static func noApps(_ query: String) -> String { tr("cleaner.noApps", query) }
        public static var measuring: String { tr("cleaner.measuring") }
        public static func appOnly(_ size: String) -> String { tr("cleaner.appOnly", size) }
        /// "App 490 MB, 1.6 GB in 5 other places"
        public static func appAndFiles(_ app: String, _ files: String, _ count: Int) -> String {
            count == 1 ? tr("cleaner.appAndFile", app, files) : tr("cleaner.appAndFiles", app, files, count)
        }
        public static var systemParts: String { tr("cleaner.systemParts") }
        public static var quitFirst: String { tr("cleaner.quitFirst") }
        public static var canRestore: String { tr("cleaner.canRestore") }
        public static var canRestorePassword: String { tr("cleaner.canRestore.password") }

        public static var delete: String { tr("cleaner.delete") }
        public static func deleteTitle(_ name: String) -> String { tr("cleaner.delete.title", name) }
        public static var deleteConfirm: String { tr("cleaner.delete.confirm") }
        public static func notDeleted(_ name: String) -> String { tr("cleaner.notDeleted", name) }

        /// "23 items, 9.4 GB"
        public static func items(_ count: Int, _ size: String) -> String { tr("cleaner.files", itemCount(count), size) }
        public static func itemCount(_ count: Int) -> String { count == 1 ? tr("cleaner.trash.item") : tr("cleaner.trash.items", count) }
        public static var trashGo: String { tr("cleaner.trash.go") }
        public static var trashLook: String { tr("cleaner.trash.look") }
        public static func trashInstaller(_ app: String) -> String { tr("cleaner.trash.installer", app) }
        public static func trashCopy(_ place: String) -> String { tr("cleaner.trash.copy", place) }
        public static var trashInstalledApp: String { tr("cleaner.trash.installedApp") }
        public static var trashUnfinished: String { tr("cleaner.trash.unfinished") }
        public static var trashMadeAgain: String { tr("cleaner.trash.madeAgain") }
        /// With a time such as "5 weeks ago".
        public static func trashRemoved(_ time: String) -> String { tr("cleaner.trash.removed", time) }
        public static func trashOnlyOne(_ time: String) -> String { tr("cleaner.trash.onlyOne", time) }
        public static func trashOther(_ time: String) -> String { tr("cleaner.trash.other", time) }
        public static var trashRest: String { tr("cleaner.trash.rest") }
        public static func trashDelete(_ name: String) -> String { tr("cleaner.trash.delete", name) }
        public static func trashDeleteDetail(_ size: String) -> String { tr("cleaner.trash.delete.detail", size) }
        public static var trashStays: String { tr("cleaner.trash.stays") }
        public static var trashEmpty: String { tr("cleaner.trash.empty") }
        public static var trashAccess: String { tr("cleaner.trash.access") }

        /// By the name of the group ("left") or kind ("login").
        public static func startupGroup(_ group: String) -> String { tr("cleaner.startup.group.\(group)") }
        public static func startupKind(_ kind: String) -> String { tr("cleaner.startup.kind.\(kind)") }
        /// "Runs in the background, running now"
        public static func startupRunning(_ kind: String) -> String { tr("cleaner.startup.running", kind) }
        public static func startupParts(_ count: Int) -> String { tr("cleaner.startup.parts", count) }
        public static var startupLocked: String { tr("cleaner.startup.locked") }
        public static var startupNote: String { tr("cleaner.startup.note") }
        public static func startupRefused(_ name: String) -> String { tr("cleaner.startup.refused", name) }
        public static var startupRefusedDetail: String { tr("cleaner.startup.refused.detail") }

        /// "48 files, 28.9 GB"
        public static func files(_ count: Int, _ size: String) -> String { tr("cleaner.files", fileCount(count), size) }
        public static func fileCount(_ count: Int) -> String { count == 1 ? tr("cleaner.file") : tr("cleaner.fileCount", count) }
        public static var size: String { tr("cleaner.size") }
        public static func orMore(_ size: String) -> String { tr("cleaner.orMore", size) }
        public static var lastOpened: String { tr("cleaner.lastOpened") }
        /// Months, or 0 for any time.
        public static func age(_ months: Int) -> String { tr("cleaner.age.\(months)") }
        /// "~/Downloads, used 3 months ago"
        public static func opened(_ place: String, _ time: String) -> String { tr("cleaner.opened", place, time) }
        /// "21 copies, 150 MB"
        public static func copies(_ count: Int, _ size: String) -> String { count == 1 ? tr("cleaner.copy", size) : tr("cleaner.copies", count, size) }
        public static var mapMac: String { tr("cleaner.map.mac") }
        public static var mapHidden: String { tr("cleaner.map.hidden") }
        public static func mapSmaller(_ count: Int) -> String { tr("cleaner.map.smaller", count) }
        public static var mapUp: String { tr("cleaner.map.up") }
        public static func mapRest(_ size: String) -> String { tr("cleaner.map.rest", size) }
        public static var comparing: String { tr("cleaner.comparing") }
        public static var keep: String { tr("cleaner.keep") }
        public static var showInFinder: String { tr("cleaner.showInFinder") }
        public static func showInFinderName(_ name: String) -> String { tr("cleaner.showInFinder.name", name) }
        public static func unread(_ names: [String]) -> String { tr("cleaner.unread", Removal.list(names)) }

        /// The folder in the Trash: "Postman, removed by guBOX".
        public static func folder(_ name: String) -> String { tr("cleaner.folder", name) }
        public static var inTrash: String { tr("cleaner.inTrash") }
        public static var restore: String { tr("cleaner.restore") }
        public static func restoreName(_ name: String) -> String { tr("cleaner.restore.name", name) }
        public static func notMoved(_ name: String) -> String { tr("cleaner.notMoved", name) }
        public static func movedInPart(_ name: String) -> String { tr("cleaner.movedInPart", name) }
        public static var movedInPartDetail: String { tr("cleaner.movedInPart.detail") }
        public static func notRestored(_ name: String) -> String { tr("cleaner.notRestored", name) }
        public static func restoredInPart(_ name: String) -> String { tr("cleaner.restoredInPart", name) }
        public static func inTheWay(_ names: [String]) -> String { tr("cleaner.inTheWay", Removal.list(names)) }
        public static var needsFinder: String { tr("cleaner.needsFinder") }
        public static var nothingLost: String { tr("cleaner.nothingLost") }
    }

    public enum NetworkAnalyzer {
        public static var title: String { tr("networkAnalyzer.title") }
        public static var apps: String { tr("networkAnalyzer.apps") }
        public static var log: String { tr("networkAnalyzer.log") }
        public static var claudeCode: String { tr("networkAnalyzer.claudeCode") }
        public static var record: String { tr("networkAnalyzer.record") }
        public static var stop: String { tr("networkAnalyzer.stop") }
        public static var clear: String { tr("networkAnalyzer.clear") }
        public static var recording: String { tr("networkAnalyzer.recording") }
        public static var notRecording: String { tr("networkAnalyzer.notRecording") }
        public static var noMatches: String { tr("networkAnalyzer.noMatches") }
        public static var pressRecord: String { tr("networkAnalyzer.pressRecord") }
        public static var waitingLog: String { tr("networkAnalyzer.waitingLog") }
        public static var changeAndRecord: String { tr("networkAnalyzer.changeAndRecord") }
        public static var changeFolder: String { tr("networkAnalyzer.changeFolder") }
        public static var choose: String { tr("networkAnalyzer.choose") }
        public static var chooseApp: String { tr("networkAnalyzer.chooseApp") }
        public static var logIdle: String { tr("networkAnalyzer.logIdle") }
        public static var logAsking: String { tr("networkAnalyzer.logAsking") }
        public static var logStarting: String { tr("networkAnalyzer.logStarting") }
        public static var logRecording: String { tr("networkAnalyzer.logRecording") }
        public static var stoppedLog: String { tr("networkAnalyzer.stoppedLog") }
        public static var lost: String { tr("networkAnalyzer.lost") }
        public static var noPassword: String { tr("networkAnalyzer.noPassword") }
        public static var noRules: String { tr("networkAnalyzer.noRules") }
        public static var selectLine: String { tr("networkAnalyzer.selectLine") }
        public static var noDetails: String { tr("networkAnalyzer.noDetails") }
        public static var app: String { tr("networkAnalyzer.app") }
        public static var allApps: String { tr("networkAnalyzer.allApps") }
        public static var domain: String { tr("networkAnalyzer.domain") }
        public static var domainHelp: String { tr("networkAnalyzer.domainHelp") }
        public static var address: String { tr("networkAnalyzer.address") }
        public static var portTitle: String { tr("networkAnalyzer.portTitle") }
        public static var time: String { tr("networkAnalyzer.time") }
        public static var wholeRecording: String { tr("networkAnalyzer.wholeRecording") }
        public static var lastSeconds: String { tr("networkAnalyzer.lastSeconds") }
        public static var lastMinute: String { tr("networkAnalyzer.lastMinute") }
        public static var other: String { tr("networkAnalyzer.other") }
        public static var connection: String { tr("networkAnalyzer.connection") }
        public static var failed: String { tr("networkAnalyzer.failed") }
        public static var errors: String { tr("networkAnalyzer.errors") }
        public static var newDomain: String { tr("networkAnalyzer.newDomain") }
        public static var resetFilters: String { tr("networkAnalyzer.resetFilters") }
        public static var process: String { tr("networkAnalyzer.process") }
        public static var type: String { tr("networkAnalyzer.type") }
        public static var url: String { tr("networkAnalyzer.url") }
        public static var duration: String { tr("networkAnalyzer.duration") }
        public static func alreadyOpen(_ app: String) -> String { tr("networkAnalyzer.alreadyOpen", app) }
        public static func notOpened(_ app: String) -> String { tr("networkAnalyzer.notOpened", app) }
        public static func stoppedApps(_ app: String) -> String { tr("networkAnalyzer.stoppedApps", app) }
        public static func waitingApps(_ app: String) -> String { tr("networkAnalyzer.waitingApps", app) }
        public static func appsIdle(_ app: String) -> String { tr("networkAnalyzer.appsIdle", app) }
        public static func appsRecording(_ app: String) -> String { tr("networkAnalyzer.appsRecording", app) }
        public static func claudeIdle(_ folder: String) -> String { tr("networkAnalyzer.claudeIdle", folder) }
        public static func milliseconds(_ count: Int) -> String { tr("networkAnalyzer.milliseconds", count.formatted()) }
        public static func lines(_ shown: Int, _ all: Int) -> String { tr("networkAnalyzer.lines", shown.formatted(), all.formatted()) }
        public static var suspicious: String { tr("networkAnalyzer.suspicious") }
        public static func suspiciousCount(_ count: Int) -> String { tr("networkAnalyzer.suspicious.count", count.formatted()) }
        public static var reported: String { tr("networkAnalyzer.reported") }
        public static var needsList: String { tr("networkAnalyzer.needsList") }
        public static func port(_ address: String, _ port: Int) -> String {
            address.isEmpty ? tr("networkAnalyzer.port", "\(port)") : tr("networkAnalyzer.addressPort", address, "\(port)")
        }
    }

    public enum Section {
        public static var home: String { tr("section.home") }
        public static var scroll: String { tr("section.scroll") }
        public static var menuBar: String { tr("section.menuBar") }
        public static var island: String { tr("section.island") }
        public static var cleaner: String { tr("section.cleaner") }
        public static var agent: String { tr("section.agent") }
        public static var voice: String { tr("section.voice") }
        public static var android: String { tr("section.android") }
        public static var network: String { tr("section.network") }
        public static var settings: String { tr("section.settings") }
        public static var scrollDescription: String { tr("section.scroll.description") }
        public static var menuBarDescription: String { tr("section.menuBar.description") }
        public static var islandDescription: String { tr("section.island.description") }
        public static var voiceDescription: String { tr("section.voice.description") }
        public static var androidDescription: String { tr("section.android.description") }
        public static var networkDescription: String { tr("section.network.description") }
        public static var cleanerDescription: String { tr("section.cleaner.description") }
        public static var agentDescription: String { tr("section.agent.description") }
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
