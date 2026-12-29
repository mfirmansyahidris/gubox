import Foundation

/// The Voice feature's settings, read by its helper and edited in the dashboard.
public struct VoiceSettings: Equatable, Sendable {
    /// The real microphone, by its Core Audio ID. Nil follows the Mac's Sound settings.
    public var microphone: String?
    /// Off: everyone is heard.
    public var onlyMyVoice = true
    /// Takes out sounds that aren't voices; works with or without `onlyMyVoice`.
    public var reducesNoise = false
    /// How much of them goes, from 0 to 1.
    public var noiseStrength = 1.0
    public static let noiseStrengthRange = 0.1...1.0
    /// How alike a voice has to be, from 0 to 1.
    public var matching = Self.defaultMatching

    /// Measured with a real voice and microphone: at 0.45 a good part of it was lost. Voices
    /// made by the Mac are much more even, and match better than people do.
    public static let defaultMatching = 0.35
    public static let matchingRange = 0.2...0.5

    public init() {}

    private enum Keys {
        static let microphone = "settings.voice.microphone"
        static let onlyMyVoice = "settings.voice.onlyMyVoice"
        static let reducesNoise = "settings.voice.reducesNoise"
        static let noiseStrength = "settings.voice.noiseStrength"
        static let matching = "settings.voice.matching"
    }

    public static func load(from defaults: UserDefaults = GuBoxProcess.sharedDefaults) -> VoiceSettings {
        var settings = VoiceSettings()
        settings.microphone = defaults.object(forKey: Keys.microphone) as? String
        settings.onlyMyVoice = defaults.object(forKey: Keys.onlyMyVoice) as? Bool ?? true
        settings.reducesNoise = defaults.object(forKey: Keys.reducesNoise) as? Bool ?? false
        if let value = defaults.object(forKey: Keys.noiseStrength) as? Double {
            settings.noiseStrength = min(max(value, noiseStrengthRange.lowerBound), noiseStrengthRange.upperBound)
        }
        if let value = defaults.object(forKey: Keys.matching) as? Double {
            settings.matching = min(max(value, matchingRange.lowerBound), matchingRange.upperBound)
        }
        return settings
    }

    /// Removes the settings, and what the helper last reported.
    static func forget(from defaults: UserDefaults = GuBoxProcess.sharedDefaults) {
        for key in [Keys.microphone, Keys.onlyMyVoice, Keys.reducesNoise, Keys.noiseStrength, Keys.matching, VoiceStatus.key] { defaults.removeObject(forKey: key) }
    }

    public func save(to defaults: UserDefaults = GuBoxProcess.sharedDefaults) {
        if let microphone {
            defaults.set(microphone, forKey: Keys.microphone)
        } else {
            defaults.removeObject(forKey: Keys.microphone)
        }
        defaults.set(onlyMyVoice, forKey: Keys.onlyMyVoice)
        defaults.set(reducesNoise, forKey: Keys.reducesNoise)
        defaults.set(noiseStrength, forKey: Keys.noiseStrength)
        defaults.set(matching, forKey: Keys.matching)
    }
}
