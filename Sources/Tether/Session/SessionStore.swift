import AppKit
import Foundation

/// Photos taken this session, in the order they arrived.
@MainActor
final class SessionStore: ObservableObject {
    struct Shot: Identifiable {
        let id: String              // file stem, so RAW + JPEG pairs become one shot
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

    var selectedShot: Shot? { shots.first { $0.id == selectedID } }
    var selectedIndex: Int? { shots.firstIndex { $0.id == selectedID } }

    private static func stem(_ name: String) -> String { (name as NSString).deletingPathExtension }

    func downloadBegan(_ filename: String) {
        let id = Self.stem(filename)
        if !shots.contains(where: { $0.id == id }) { shots.append(Shot(id: id)) }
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
        if !shots.contains(where: { $0.id == id }) { shots.append(Shot(id: id)) }
        guard let i = shots.firstIndex(where: { $0.id == id }) else { return }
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
        let current = selectedIndex ?? shots.count
        let next = min(max(current + delta, 0), shots.count)
        selectedID = next == shots.count ? nil : shots[next].id
    }

    func revealFolder() {
        if let file = selectedShot?.bestFile {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } else {
            NSWorkspace.shared.open(folder)
        }
    }
}
