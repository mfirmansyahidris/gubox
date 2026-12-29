import Foundation

/// The user's voice as the model describes it. The recording itself is never saved.
struct SavedVoice: Codable, Equatable {
    var model = VoicePrint.model
    /// One for each tone that was recorded, the normal one first. An average of them would be
    /// less like any.
    var prints: [[Float]]

    private enum Keys: String, CodingKey {
        case model, prints
        /// Before there were tones.
        case print, raised
    }

    init(model: String = VoicePrint.model, prints: [[Float]]) {
        self.model = model
        self.prints = prints
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        model = try values.decode(String.self, forKey: .model)
        if let prints = try values.decodeIfPresent([[Float]].self, forKey: .prints) {
            self.prints = prints
        } else {
            prints = [try values.decode([Float].self, forKey: .print)]
            if let raised = try values.decodeIfPresent([Float].self, forKey: .raised) { prints.append(raised) }
        }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: Keys.self)
        try values.encode(model, forKey: .model)
        try values.encode(prints, forKey: .prints)
    }

    static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("guBOX Voice/voice.json")

    /// Nil when there is none, or it was made with another model.
    static func load(from file: URL = file) -> SavedVoice? {
        guard let data = try? Data(contentsOf: file), let voice = try? JSONDecoder().decode(SavedVoice.self, from: data),
              voice.model == VoicePrint.model, !voice.prints.isEmpty,
              voice.prints.allSatisfy({ $0.count == VoicePrint.size }) else { return nil }
        return voice
    }

    static func delete(_ file: URL = file) throws {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        try FileManager.default.removeItem(at: file)
    }

    func save(to file: URL = file) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
