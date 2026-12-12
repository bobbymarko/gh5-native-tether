import AppKit
import Foundation

/// A photo editor Tether can hand photos to.
struct Editor: Identifiable, Hashable {
    let id: String      // bundle identifier
    let name: String
    var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }

    static let known = [
        Editor(id: "org.darktable", name: "darktable"),
        Editor(id: "com.adobe.LightroomClassicCC7", name: "Lightroom Classic"),
        Editor(id: "com.adobe.Photoshop", name: "Photoshop"),
        Editor(id: "com.apple.Preview", name: "Preview"),
    ]

    /// The known editors that are installed, in the order above.
    static var installed: [Editor] { known.filter { $0.url != nil } }
}

/// Hands photos to an editor, and copies each download into a drop folder (for Lightroom Classic's Auto Import).
@MainActor
final class Handoff: ObservableObject {
    @Published var editorID = UserDefaults.standard.string(forKey: "editor") ?? Editor.installed.first?.id ?? "com.apple.Preview" {
        didSet { UserDefaults.standard.set(editorID, forKey: "editor") }
    }
    /// A folder every download is also copied into, or nil.
    @Published private(set) var dropFolder: URL? = UserDefaults.standard.string(forKey: "dropFolder").map { URL(fileURLWithPath: $0, isDirectory: true) }

    var editor: Editor? { Editor.known.first { $0.id == editorID && $0.url != nil } ?? Editor.installed.first }

    /// Opens photos (or a folder, which darktable imports as a film roll) in the chosen editor.
    func open(_ urls: [URL], onError: @escaping (String) -> Void) {
        guard let editor, let app = editor.url else { onError("No photo editor found."); return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: config) { _, error in
            if let error {
                DispatchQueue.main.async { onError("Couldn't open \(editor.name): \(error.localizedDescription)") }
            }
        }
    }

    func chooseDropFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Copy Here"
        panel.message = "Each photo is also copied here as it downloads. Point Lightroom Classic's Auto Import at this folder."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        dropFolder = url
        UserDefaults.standard.set(url.path, forKey: "dropFolder")
    }

    func stopCopying() {
        dropFolder = nil
        UserDefaults.standard.removeObject(forKey: "dropFolder")
    }

    /// Copies a fresh download (and its sidecars, if any) into the drop folder. Lightroom moves files out of an
    /// Auto Import folder, so Tether's own copy stays where it is.
    func copyToDrop(_ file: URL) throws {
        guard let dropFolder else { return }
        let fm = FileManager.default
        try fm.createDirectory(at: dropFolder, withIntermediateDirectories: true)
        var target = dropFolder.appendingPathComponent(file.lastPathComponent)
        var n = 2
        while fm.fileExists(atPath: target.path) {
            let stem = file.deletingPathExtension().lastPathComponent
            target = dropFolder.appendingPathComponent("\(stem)-\(n)").appendingPathExtension(file.pathExtension)
            n += 1
        }
        try fm.copyItem(at: file, to: target)
    }
}
