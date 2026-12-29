import Foundation
import GuBoxKit

/// What an agent can call. One switch in guBOX can stand for more than one of these.
enum AgentCall: String, CaseIterable {
    case showAlert = "show_alert"
    case askQuestion = "ask_question"
    case addToShelf = "add_to_file_shelf"
    case keepAwake = "keep_awake"
    case figures = "mac_figures"
    case diskUsage = "disk_usage"
    case cleanable = "cleanable_files"
    case connections = "network_connections"

    static let maxTitle = 60
    static let maxQuestion = 90
    static let maxChoices = 3
    static let maxChoice = 16
    static let maxFiles = 20
    static let maxMinutes = 240

    var tool: AgentTool {
        switch self {
        case .showAlert: .alert
        case .askQuestion: .question
        case .addToShelf: .shelf
        case .keepAwake: .awake
        case .figures: .figures
        case .diskUsage, .cleanable: .disk
        case .connections: .connections
        }
    }

    private var title: String {
        switch self {
        case .showAlert: "Show an alert in the notch"
        case .askQuestion: "Ask the user in the notch"
        case .addToShelf: "Put files on the File shelf"
        case .keepAwake: "Keep the Mac awake"
        case .figures: "The Mac's figures"
        case .diskUsage: "What fills the disk"
        case .cleanable: "Caches and leftovers"
        case .connections: "Network connections"
        }
    }

    private var text: String {
        switch self {
        case .showAlert: """
            Shows a short alert at the notch, on top of whatever app the user is in. Use it when a long task has ended \
            or needs the user, or when they asked to be told. Not for each step.
            """
        case .askQuestion: """
            Asks the user one short question at the notch, with up to three buttons, and waits for the answer. Use it \
            when the work can't go on without a choice and the user may be in another app. The result is the text of \
            the button, or says that there was no answer: then don't assume one.
            """
        case .addToShelf: """
            Puts files on the File shelf in the notch, from where the user can drag them into any app. The files stay \
            where they are. For finished files the user will want to use, such as an export.
            """
        case .keepAwake: """
            Keeps the Mac and its display awake during a long task, for up to 4 hours. It does not keep it awake with \
            the lid closed. Call it with 0 minutes when the task is done.
            """
        case .figures: "CPU, memory, disk, battery and temperatures now, and the apps that use the most. Takes about 2 seconds."
        case .diskUsage: """
            The largest files and folders in one folder, or on the whole Mac without a folder. Read only. \
            The whole Mac can take minutes; one folder is faster.
            """
        case .cleanable: """
            How much caches, logs and leftovers of removed apps take. Read only: the user can move them to the Trash on \
            guBOX's Cleaner page.
            """
        case .connections: """
            Which app connected to which server, while the user records on guBOX's Network page. Shows servers, not pages \
            or contents, and marks servers reported for malware, phishing or scams.
            """
        }
    }

    private var input: (properties: [String: JSON], required: [JSON]) {
        switch self {
        case .showAlert:
            (["title": ["type": "string", "maxLength": .int(Self.maxTitle), "description": "What happened, such as \"Tests passed\"."],
              "level": ["type": "string", "enum": ["good", "warning", "critical"],
                        "description": "The colour: green, orange or red. Critical stays until the user dismisses it."]], ["title"])
        case .askQuestion:
            (["question": ["type": "string", "maxLength": .int(Self.maxQuestion)],
              "choices": ["type": "array", "minItems": 1, "maxItems": .int(Self.maxChoices),
                          "items": ["type": "string", "maxLength": .int(Self.maxChoice)],
                          "description": "The texts of the buttons, the one you suggest first."]], ["question", "choices"])
        case .addToShelf:
            (["paths": ["type": "array", "minItems": 1, "maxItems": .int(Self.maxFiles), "items": ["type": "string"],
                        "description": "Absolute paths."]], ["paths"])
        case .keepAwake:
            (["minutes": ["type": "integer", "minimum": 0, "maximum": .int(Self.maxMinutes)]], ["minutes"])
        case .diskUsage:
            (["folder": ["type": "string", "description": "Absolute path, or starting with ~."]], [])
        case .connections:
            (["app": ["type": "string", "description": "Only apps with this in their name."]], [])
        case .figures, .cleanable: ([:], [])
        }
    }

    var description: JSON {
        ["name": .string(rawValue), "title": .string(title), "description": .string(text),
         "inputSchema": ["type": "object", "properties": .object(input.properties), "required": .array(input.required), "additionalProperties": false],
         "annotations": ["title": .string(title), "readOnlyHint": .bool(!tool.needsNotch), "destructiveHint": false, "openWorldHint": false]]
    }
}

/// Told to the agent, so that it can call again.
struct CallError: Error { let text: String }
