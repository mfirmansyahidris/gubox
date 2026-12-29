import AppKit
import GuBoxKit

/// What Claude and other agents ask of the Notch, through guBOX's MCP server. Listens only
/// while MCP is on.
@MainActor
final class AgentDesk {
    /// Waits for the user's answer.
    struct Question {
        let alert: NotchAlert
        let choices: [String]
        fileprivate let call: AgentListener.Call
    }

    /// Why nothing can be shown now, or nil.
    var obstacle: () -> String? = { nil }
    var onAlert: ((NotchAlert) -> Void)?
    /// A question came or went.
    var onQuestions: (() -> Void)?
    /// False when the shelf is switched off.
    var addToShelf: ([URL]) -> Bool = { _ in false }
    /// Returns what to tell the agent.
    var keepAwake: (_ minutes: Int?, _ owner: String) -> AgentReply = { _, _ in .failed("") }

    /// The first one shows.
    private(set) var questions: [Question] = []
    private var listener: AgentListener?
    private var limit = AlertLimit()
    private static let mostQuestions = 5

    /// Reads the switch again.
    func update() {
        guard AgentAccess.isOn() else {
            listener?.stop()
            listener = nil
            return
        }
        if listener == nil { listener = AgentListener(at: AgentSocket.notch) { [weak self] in self?.take($0) } }
    }

    private func take(_ call: AgentListener.Call) {
        // The server looks too, but any program of the user's can write to the socket.
        guard call.request.tool.isOffered(hasNotch: true) else { return call.answer(.failed("The user switched this off in guBOX.")) }
        switch call.request {
        case .alert(let title, let level, let source):
            let title = AlertLink.oneLine(title)
            guard !title.isEmpty else { return call.answer(.failed("The title is empty.")) }
            if let obstacle = obstacle() { return call.answer(.failed("Not shown: \(obstacle)")) }
            guard limit.allows() else { return call.answer(.failed("Not shown: too many alerts in a minute.")) }
            onAlert?(.agent(title, level: AlertLink.Level(rawValue: level) ?? .none, source: AlertLink.oneLine(source)))
            call.answer(.done("Shown."))
        case .question(let title, let choices, let source):
            let title = AlertLink.oneLine(title), choices = choices.map(AlertLink.oneLine)
            guard !title.isEmpty, (1...3).contains(choices.count), !choices.contains("") else {
                return call.answer(.failed("A question needs a text and 1 to 3 choices."))
            }
            guard questions.count < Self.mostQuestions else { return call.answer(.failed("Too many questions are waiting.")) }
            let alert = NotchAlert.question(title, choices: choices, source: AlertLink.oneLine(source))
            questions.append(Question(alert: alert, choices: choices, call: call))
            call.onGone = { [weak self] in
                self?.questions.removeAll { $0.alert.id == alert.id }
                self?.onQuestions?()
            }
            onQuestions?()
        case .shelf(let paths):
            let files = paths.prefix(100).map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
            guard !files.isEmpty else { return call.answer(.failed("None of these files is there.")) }
            call.answer(addToShelf(files) ? .done("On the File shelf: \(files.map(\.lastPathComponent).joined(separator: ", ")).")
                : .failed("The File shelf is switched off in the Notch's settings."))
        case .awake(let minutes, let owner):
            call.answer(keepAwake(minutes.map { min(max($0, 1), 240) }, owner))
        case .connections:
            call.answer(.failed("The Notch doesn't know this."))
        }
    }

    /// `choice` nil: the user sent the question away.
    func answer(_ id: UUID, choice: Int?) {
        guard let index = questions.firstIndex(where: { $0.alert.id == id }) else { return }
        let question = questions.remove(at: index)
        let text = choice.flatMap { question.choices.indices.contains($0) ? question.choices[$0] : nil }
        question.call.answer(text.map { .done("The user chose: \($0)") } ?? .done("The user closed the question without an answer."))
    }
}
