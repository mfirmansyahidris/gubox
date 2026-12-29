import Foundation

public enum FullDiskAccess {
    /// Only an app with Full Disk Access can open this file. Trying does not make macOS ask.
    public static var isOn: Bool {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let descriptor = open(library.appendingPathComponent("Application Support/com.apple.TCC/TCC.db").path, O_RDONLY)
        guard descriptor >= 0 else { return false }
        close(descriptor)
        return true
    }
}
