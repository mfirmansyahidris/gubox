import AppKit
import GuBoxKit

/// When the user moves guBOX to the Trash, the notch, which still runs from there, offers to
/// finish uninstalling or to put it back. It says nothing before that.
@MainActor
final class RemovalNotice {
    /// Where the card grows from; nil without a screen.
    var place: (() -> NotchCard.Place?)?
    /// Just before the card shows, to clear the notch.
    var onShow: (() -> Void)?
    /// The card has gone.
    var onHidden: (() -> Void)?
    var isShowing: Bool { card != nil }

    private enum Step {
        case ask, confirm
        case message(symbol: String, tone: NotchAlert.Tone, title: String, detail: String)
    }

    private let dashboard = GuBoxProcess.dashboardPlace
    private lazy var watcher = AppTrashWatcher(app: dashboard)
    private var card: NotchCard?
    private var step: Step?
    /// Uninstalling: the dashboard coming back or a new screen changes nothing now.
    private var isRemoving = false

    func start() {
        watcher.onPresent = { [weak self] in self?.dashboardIsThere() }
        watcher.onTrashed = { [weak self] in
            guard let self, !self.isRemoving else { return }
            FeatureLoginItem.leave(for: .island)
            self.onShow?()
            self.show(.ask)
        }
        watcher.start()
    }

    /// The screens or the notch's look changed.
    func placeAgain() {
        guard card != nil, let step else { return }
        card?.orderOut(nil)
        card = nil
        show(step)
    }

    private func dashboardIsThere() {
        let dashboard = dashboard
        Task.detached(priority: .utility) { await DashboardCopy.save(dashboard) }
        // Put back in the Finder: the question answered itself.
        guard !isRemoving else { return }
        switch step {
        case .ask, .confirm:
            hide()
            startAgain()
        default: break
        }
    }

    /// guBOX is back: so are Start at login and the other features.
    private func startAgain() {
        FeatureLoginItem.apply(for: .island)
        Task {
            for feature in features where feature != .island { await feature.start() }
        }
    }

    // MARK: The card

    private func show(_ step: Step) {
        guard let card = card ?? place?().map(NotchCard.init) else { return }
        self.card = card
        self.step = step
        card.show(content(for: step))
    }

    private func hide() {
        step = nil
        let old = card
        card = nil
        old?.hide { [weak self] in self?.onHidden?() }
    }

    /// Shows how it went, then goes away.
    private func finish(_ symbol: String, _ tone: NotchAlert.Tone, _ title: String, _ detail: String, seconds: Double = 5) async {
        show(.message(symbol: symbol, tone: tone, title: title, detail: detail))
        let shown = card
        try? await Task.sleep(for: .seconds(seconds))
        if card === shown, case .message = step { hide() }
    }

    private var features: [GuBoxFeature] { GuBoxFeature.allCases.filter(\.isAdded) }

    private func content(for step: Step) -> NotchCard.Content {
        switch step {
        case .ask:
            return .init(
                symbol: "trash", tone: .warning, title: L10n.Removal.trashedTitle,
                detail: L10n.Removal.takesAlong(features.map(\.shortName)),
                buttons: [
                    .init(L10n.Removal.uninstallAll, isDestructive: true) { [weak self] in self?.show(.confirm) },
                    .init(L10n.Removal.putBack) { [weak self] in self?.putBack() }
                ])
        case .confirm:
            return .init(
                symbol: "exclamationmark.triangle", tone: .critical, title: L10n.Removal.confirmTitle,
                detail: L10n.Removal.confirmDetail,
                apps: features.map { .init(symbol: $0.symbol, name: $0.appName) },
                option: L10n.Removal.alsoData,
                buttons: [
                    .init(L10n.Removal.uninstall, isDestructive: true) { [weak self] in self?.uninstall() },
                    .init(L10n.Removal.cancel) { [weak self] in self?.show(.ask) }
                ])
        case .message(let symbol, let tone, let title, let detail):
            return .init(symbol: symbol, tone: tone, title: title, detail: detail)
        }
    }

    // MARK: Answers

    private func putBack() {
        Task {
            do {
                try DashboardCopy.restore(to: dashboard)
                startAgain()
                await finish("checkmark", .good, L10n.Removal.back, L10n.Removal.backDetail)
            } catch {
                await finish("exclamationmark.triangle", .warning, L10n.Removal.notBack, L10n.Removal.notBackDetail, seconds: 10)
            }
        }
    }

    /// This app goes last. It keeps running from the Trash until it has said how it went.
    private func uninstall() {
        let withData = card?.isOptionOn ?? false
        isRemoving = true
        card?.setBusy(L10n.Removal.uninstalling)
        Task {
            do {
                try await Uninstaller.uninstallAll(withData: withData)
                watcher.stop()
                async let data: Void = withData ? Uninstaller.finishData() : ()
                await finish("checkmark", .good, L10n.Removal.done, withData ? L10n.Removal.dataTrashed : L10n.Removal.dataKept)
                try? await Task.sleep(for: .seconds(0.4))
                await data
                exit(0)
            } catch {
                isRemoving = false
                let app = (error as? Uninstaller.Failure)?.app ?? "guBOX"
                await finish("exclamationmark.triangle", .warning, L10n.Removal.notDone, L10n.Removal.notDoneDetail(app), seconds: 10)
            }
        }
    }
}
