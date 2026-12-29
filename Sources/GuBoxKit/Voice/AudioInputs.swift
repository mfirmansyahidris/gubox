import CoreAudio
import Foundation

/// The Mac's microphones, as Core Audio lists them.
public enum AudioInputs {
    /// guBOX Mic itself, and the hidden device that guBOX Voice plays to.
    public static let guBoxMic = "guBOX-Mic"
    public static let guBoxFeed = "guBOX-Mic-Feed"

    public struct Input: Identifiable, Equatable, Sendable {
        public let id: String
        public let name: String
    }

    /// Every microphone but guBOX's own.
    public static func all() -> [Input] {
        devices().compactMap { device in
            guard inputChannels(of: device) > 0, number(kAudioDevicePropertyIsHidden, of: device) != 1,
                  let id = text(kAudioDevicePropertyDeviceUID, of: device), id != guBoxMic,
                  let name = text(kAudioObjectPropertyName, of: device) else { return nil }
            return Input(id: id, name: name)
        }
    }

    public static func device(_ id: String) -> AudioObjectID? {
        var address = address(kAudioHardwarePropertyTranslateUIDToDevice)
        var uid = id as CFString, device = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = withUnsafeMutablePointer(to: &uid) {
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<CFString>.size), $0, &size, &device)
        }
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    /// The microphone to listen to: the chosen one, else the one from Sound settings. When that
    /// is guBOX Mic itself, the Mac's own microphone.
    public static func source(_ wanted: String?) -> AudioObjectID? {
        if let wanted, let device = device(wanted) { return device }
        if let device = number(kAudioHardwarePropertyDefaultInputDevice, of: AudioObjectID(kAudioObjectSystemObject)),
           device != kAudioObjectUnknown, text(kAudioDevicePropertyDeviceUID, of: device) != guBoxMic { return device }
        let others = all().compactMap { Self.device($0.id) }
        return others.first { number(kAudioDevicePropertyTransportType, of: $0) == kAudioDeviceTransportTypeBuiltIn } ?? others.first
    }

    public static func isRunning(_ device: AudioObjectID) -> Bool {
        number(kAudioDevicePropertyDeviceIsRunningSomewhere, of: device) == 1
    }

    public static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func devices() -> [AudioObjectID] {
        var address = address(kAudioHardwarePropertyDevices), size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &list) == noErr else { return [] }
        return Array(list.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func inputChannels(of device: AudioObjectID) -> Int {
        var address = address(kAudioDevicePropertyStreamConfiguration), size: UInt32 = 0
        address.mScope = kAudioObjectPropertyScopeInput
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let memory = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { memory.deallocate() }
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, memory) == noErr else { return 0 }
        return UnsafeMutableAudioBufferListPointer(memory.assumingMemoryBound(to: AudioBufferList.self)).reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func number(_ selector: AudioObjectPropertySelector, of object: AudioObjectID) -> UInt32? {
        var address = address(selector), value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func text(_ selector: AudioObjectPropertySelector, of object: AudioObjectID) -> String? {
        var address = address(selector), value: Unmanaged<CFString>?, size = UInt32(MemoryLayout<CFString?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
