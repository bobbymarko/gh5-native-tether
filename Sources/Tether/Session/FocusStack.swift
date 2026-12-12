import Foundation

/// Focus stacking: mark the near and far points, pick a number of shots, and the app walks focus
/// from near to far in even fine steps, taking a photo at each. Each stack goes in its own folder.
@MainActor
final class FocusStack: ObservableObject {
    @Published private(set) var near: Int?
    @Published private(set) var far: Int?
    @Published var shots = max(2, UserDefaults.standard.integer(forKey: "stackShots") == 0 ? 10 : UserDefaults.standard.integer(forKey: "stackShots")) {
        didSet { UserDefaults.standard.set(shots, forKey: "stackShots") }
    }
    /// 1-based number of the shot being taken, while running.
    @Published private(set) var current: Int?
    /// Folder the running stack saves into.
    private(set) var folder: URL?

    private var task: Task<Void, Never>?

    var isRunning: Bool { current != nil }

    /// Fine steps between near and far.
    var depth: Int? {
        guard let near, let far else { return nil }
        return abs(far - near)
    }

    /// Fine steps between shots, on average.
    var spacing: Double? {
        guard let depth else { return nil }
        return Double(depth) / Double(max(shots - 1, 1))
    }

    func markNear(_ position: Int) { near = position }
    func markFar(_ position: Int) { far = position }
    func reset() { near = nil; far = nil }

    enum Failure: LocalizedError {
        case notMarked, notManual, sameSpot
        var errorDescription: String? {
            switch self {
            case .notMarked: return "Mark the near and far focus points first."
            case .notManual: return "Set the camera's focus lever to MF for focus stacking."
            case .sameSpot: return "The near and far points are the same. Move focus between marking them."
            }
        }
    }

    /// Runs the stack. `capture` takes a photo and returns once it has downloaded.
    func run(camera: CameraController, sessionFolder: URL, capture: @escaping () async throws -> Void,
             onError: @escaping (String) -> Void, onDone: @escaping (Int, URL) -> Void) {
        guard !isRunning else { return }
        guard let near, let far else { onError(Failure.notMarked.localizedDescription); return }
        guard camera.isManualFocus else { onError(Failure.notManual.localizedDescription); return }
        guard near != far else { onError(Failure.sameSpot.localizedDescription); return }

        let formatter = DateFormatter()
        formatter.dateFormat = "HH-mm-ss"
        let folder = sessionFolder.appendingPathComponent("Stack \(formatter.string(from: Date()))", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.folder = folder
        current = 0

        let towardFar = far > near   // which way "far" is in the tally
        task = Task { @MainActor in
            defer { self.current = nil; self.folder = nil; self.task = nil }
            do {
                // Go to the near point with fine steps, which repeat better than coarse ones.
                while camera.focusPosition != near {
                    try Task.checkCancellation()
                    try await camera.stepFocus(near: camera.focusPosition > near)
                }
                try await Task.sleep(nanoseconds: 300_000_000)
                let shots = self.shots
                let depth = abs(far - near)
                for i in 0..<shots {
                    try Task.checkCancellation()
                    // Spread the shots evenly from near to far.
                    let offset = Int((Double(i) * Double(depth) / Double(max(shots - 1, 1))).rounded())
                    let target = near + (towardFar ? offset : -offset)
                    var moved = false
                    while camera.focusPosition != target {
                        try Task.checkCancellation()
                        try await camera.stepFocus(near: camera.focusPosition > target)
                        moved = true
                    }
                    if moved { try await Task.sleep(nanoseconds: 300_000_000) }   // let the lens settle
                    self.current = i + 1
                    try await capture()
                }
                onDone(self.shots, folder)
            } catch is CancellationError {
                onError("Focus stack stopped.")
            } catch {
                onError(error.localizedDescription)
            }
        }
    }

    func stop() { task?.cancel() }
}
