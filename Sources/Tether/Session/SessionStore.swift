import AppKit
import Foundation

/// Photos taken this session, in the order they arrived.
@MainActor
final class SessionStore: ObservableObject {
    struct Shot: Identifiable {
        /// File stem, so RAW + JPEG pairs become one shot. Empty until the camera names a shot taken from the app.
        var id: String
        /// Stays the same when a placeholder gets its name, so its tile isn't rebuilt.
        let key = UUID()
        var files: [URL] = []
        var baseThumb: CGImage?     // ungraded, small
        var thumb: CGImage?         // with the current LUT
        var downloading = true
        /// 1–5 stars, 0 for none, -1 rejected.
        var rating = 0

        var displayName: String {
            let raw = files.first { Self.rawExtensions.contains($0.pathExtension.lowercased()) }
            return (raw ?? files.first)?.lastPathComponent ?? id
        }

        /// The file to show: the RAW if there is one, since its embedded preview is full quality.
        var bestFile: URL? {
            files.first { Self.rawExtensions.contains($0.pathExtension.lowercased()) } ?? files.first
        }

        static let rawExtensions: Set<String> = ["rw2", "raw", "dng"]
    }

    @Published private(set) var shots: [Shot] = []
    /// nil means live view.
    @Published var selectedID: String?

    let folder: URL
    var grader: ((CGImage) -> CGImage)?

    init() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        folder = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tether", isDirectory: true)
            .appendingPathComponent(formatter.string(from: Date()), isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    var selectedShot: Shot? { shots.first { !$0.id.isEmpty && $0.id == selectedID } }
    var selectedIndex: Int? { shots.firstIndex { !$0.id.isEmpty && $0.id == selectedID } }

    private static func stem(_ name: String) -> String { (name as NSString).deletingPathExtension }

    /// Adds a tile the moment the shutter is pressed. The camera names the file a few seconds later (`name(_:)`);
    /// if it never does, the tile goes away.
    func expectShot() {
        let shot = Shot(id: "")
        shots.append(shot)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            if let i = self.shots.firstIndex(where: { $0.key == shot.key }), self.shots[i].id.isEmpty { self.shots.remove(at: i) }
        }
    }

    /// The shot for a file the camera announced: an existing one, the oldest unnamed placeholder, or a new one.
    @discardableResult
    private func name(_ id: String) -> Int {
        if let i = shots.firstIndex(where: { $0.id == id }) { return i }
        if let i = shots.firstIndex(where: { $0.id.isEmpty }) { shots[i].id = id; return i }
        shots.append(Shot(id: id))
        return shots.count - 1
    }

    func downloadBegan(_ filename: String) {
        name(Self.stem(filename))
    }

    func downloadFailed(_ filename: String) {
        let id = Self.stem(filename)
        if let i = shots.firstIndex(where: { $0.id == id }), shots[i].files.isEmpty {
            if selectedID == id { selectedID = nil }
            shots.remove(at: i)
        }
    }

    func downloaded(_ url: URL) {
        let id = Self.stem(url.lastPathComponent)
        let i = name(id)
        shots[i].files.append(url)
        shots[i].downloading = false
        guard let file = shots[i].bestFile else { return }
        let grader = self.grader
        DispatchQueue.global(qos: .userInitiated).async {
            let base = StillLoader.image(at: file, maxPixel: 360)
            let graded = base.map { grader?($0) ?? $0 }
            DispatchQueue.main.async {
                guard let j = self.shots.firstIndex(where: { $0.id == id }) else { return }
                self.shots[j].baseThumb = base
                self.shots[j].thumb = graded
            }
        }
    }

    /// Re-applies the LUT to every thumbnail after the LUT changes.
    func regradeThumbnails() {
        let grader = self.grader
        let work = shots.compactMap { shot in shot.baseThumb.map { (shot.id, $0) } }
        DispatchQueue.global(qos: .userInitiated).async {
            let graded = work.map { ($0.0, grader?($0.1) ?? $0.1) }
            DispatchQueue.main.async {
                for (id, image) in graded {
                    if let j = self.shots.firstIndex(where: { $0.id == id }) { self.shots[j].thumb = image }
                }
            }
        }
    }

    func setRating(_ rating: Int, for id: String) throws {
        guard let i = shots.firstIndex(where: { $0.id == id }), let file = shots[i].bestFile else { return }
        try Sidecar.write(rating: rating, for: file)
        shots[i].rating = rating
    }

    func step(_ delta: Int) {
        guard !shots.isEmpty else { return }
        // Positions: 0..<count are photos, count is LIVE.
        let named = shots.filter { !$0.id.isEmpty }
        let current = named.firstIndex { $0.id == selectedID } ?? named.count
        let next = min(max(current + delta, 0), named.count)
        selectedID = next == named.count ? nil : named[next].id
    }

    func revealFolder() {
        if let file = selectedShot?.bestFile {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } else {
            NSWorkspace.shared.open(folder)
        }
    }
}
