import Foundation

/// Locates the SwiftPM resource bundle that holds the `.lproj` folders.
///
/// Inside the packaged app it lives in `Contents/Resources`; when running with
/// `swift run` it sits next to the binary, which `Bundle.module` finds.
public enum ResourceBundle {
    public static let current: Bundle = {
        let name = "GuBox_GuBoxKit.bundle"
        if let url = Bundle.main.resourceURL?.appendingPathComponent(name),
           let bundle = Bundle(url: url) {
            return bundle
        }
        return Bundle.module
    }()
}
