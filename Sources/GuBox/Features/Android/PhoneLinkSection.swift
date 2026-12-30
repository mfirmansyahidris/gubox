import CoreImage
import GuBoxKit
import SwiftUI

/// On the Android page: pairs the phone's app with a QR code, then says what it may do and sends to it.
struct PhoneLinkSection: View {
    @State private var pair = AndroidPair.load()
    @State private var observer: NSObjectProtocol?

    var body: some View {
        phone
        if pair?.phone != nil { OutboxSection() }
    }

    private var phone: some View {
        Section {
            if let pair, let phone = pair.phone {
                paired(phone)
                Toggle(isOn: takesFiles) {
                    Text(L10n.Android.fromPhone)
                    Text(L10n.Android.fromPhoneDetail)
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            } else {
                connect
            }
        }
        .onAppear {
            observer = GuBoxMessage.androidStatusChanged.observe { _ in pair = AndroidPair.load() ?? pair }
            pair = AndroidPair.load()
            if pair == nil { change(AndroidPair()) }
        }
        .onDisappear {
            observer.map(DistributedNotificationCenter.default().removeObserver)
            observer = nil
            // A code that nobody scanned is worth nothing once it is out of sight.
            if let saved = AndroidPair.load(), saved.phone == nil { change(nil) }
        }
    }

    private var connect: some View {
        HStack(spacing: 16) {
            if let code = pair.flatMap({ Self.code($0.link(addresses: AndroidPair.addresses())) }) {
                Image(decorative: code, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 148, height: 148)
                    .padding(10)
                    // Cameras need it dark on light, also in dark mode.
                    .background(.white, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityElement()
                    .accessibilityLabel(L10n.Android.connectCode)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.Android.connect).fontWeight(.medium)
                Text(L10n.Android.connectDetail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }

    private func paired(_ phone: String) -> some View {
        HStack(spacing: 12) {
            CleanerIcon(symbol: "iphone.gen1.radiowaves.left.and.right", tint: .green, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(phone).fontWeight(.medium)
                Text(L10n.Android.paired).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button(L10n.Android.unpair) {
                // It was for this phone.
                AndroidOutbox().removeAll()
                change(AndroidPair())
            }
        }
    }

    private var takesFiles: Binding<Bool> {
        Binding { pair?.takesFiles ?? true } set: { takes in
            guard var new = AndroidPair.load() ?? pair else { return }
            new.takesFiles = takes
            change(new)
        }
    }

    /// The helper listens with the new one, or stops.
    private func change(_ new: AndroidPair?) {
        if let new { try? new.save() } else { AndroidPair.remove() }
        pair = new
        AndroidCommand.pair.send()
    }

    private static func code(_ text: String) -> CGImage? {
        let filter = CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data(text.utf8), "inputCorrectionLevel": "M"])
        return filter?.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
    }
}
