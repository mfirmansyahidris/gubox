import AppKit
import CoreGraphics
import LookoutKit

/// Flips scroll events so mice and trackpads each scroll the way the user chose. An
/// event tap sees every scroll event after macOS applied its own "natural scrolling"
/// setting; an event is flipped when that result differs from the device's choice.
///
/// Trackpads (and the Magic Mouse) send continuous scroll events; mouse wheels do not.
/// The tap costs nothing while you are not scrolling.
@MainActor
final class ScrollReverser {
    var settings = ScrollSettings() {
        didSet { state.settings = settings }
    }

    private let state = TapState()
    private var source: CFRunLoopSource?

    func start() {
        guard state.tap == nil else { return }
        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: scrollTapCallback,
            userInfo: Unmanaged.passUnretained(state).toOpaque()
        ) else { return }
        state.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.source = source
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        guard let tap = state.tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        CFMachPortInvalidate(tap)
        state.tap = nil
        source = nil
    }
}

/// What the tap callback reads. The tap runs on the main run loop, so it is only ever
/// touched from the main thread.
final class TapState: @unchecked Sendable {
    var settings = ScrollSettings()
    var tap: CFMachPort?

    /// Applies the user's choice to one scroll event, in place.
    func adjust(_ event: CGEvent) {
        let continuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        let wanted = continuous ? settings.trackpad : settings.mouse
        // Whether macOS already turned this event around for natural scrolling.
        let isNatural = NSEvent(cgEvent: event)?.isDirectionInvertedFromDevice ?? false
        guard (wanted == .natural) != isNatural else { return }

        Self.flip(event, delta: .scrollWheelEventDeltaAxis1,
                  fixed: .scrollWheelEventFixedPtDeltaAxis1, point: .scrollWheelEventPointDeltaAxis1)
        if settings.reverseHorizontal {
            Self.flip(event, delta: .scrollWheelEventDeltaAxis2,
                      fixed: .scrollWheelEventFixedPtDeltaAxis2, point: .scrollWheelEventPointDeltaAxis2)
        }
    }

    private static func flip(_ event: CGEvent, delta: CGEventField, fixed: CGEventField, point: CGEventField) {
        let deltaValue = event.getIntegerValueField(delta)
        let fixedValue = event.getDoubleValueField(fixed)
        let pointValue = event.getIntegerValueField(point)
        // Setting the line delta recomputes the others, so it goes first.
        event.setIntegerValueField(delta, value: -deltaValue)
        event.setDoubleValueField(fixed, value: -fixedValue)
        event.setIntegerValueField(point, value: -pointValue)
    }
}

private func scrollTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let state = Unmanaged<TapState>.fromOpaque(userInfo).takeUnretainedValue()
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        // macOS switches a slow tap off; switch it back on.
        if let tap = state.tap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    case .scrollWheel:
        state.adjust(event)
    default:
        break
    }
    return Unmanaged.passUnretained(event)
}
