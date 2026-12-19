import AppKit
import CryptoKit
import Foundation
import Security

/// Checks GitHub Releases for a newer version and, if the user agrees, downloads it, puts it in this app's place and
/// relaunches. The download must match the checksum GitHub lists for it, and the app inside must be GH5 Tether at the
/// expected version with an intact signature. (Releases are ad hoc signed, so the signature proves the app isn't
/// damaged, not who made it; trust comes from GitHub over HTTPS, the same as downloading it by hand.)
@MainActor
final class Updater: ObservableObject {
    static let releasesPage = URL(string: "https://github.com/bobbymarko/gh5-native-tether/releases/latest")!
    private static let feed = URL(string: "https://api.github.com/repos/bobbymarko/gh5-native-tether/releases/latest")!
    private static let interval: TimeInterval = 24 * 60 * 60

    /// Shows a short message in the window.
    var onMessage: ((String) -> Void)?
    /// True while relaunching would lose work: a photo still downloading, or a focus stack running.
    var isBusy: () -> Bool = { false }

    @Published private(set) var working = false
    @Published var automatic = UserDefaults.standard.object(forKey: "checkForUpdates") as? Bool ?? true {
        didSet { UserDefaults.standard.set(automatic, forKey: "checkForUpdates") }
    }

    struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let digest: String?
            let browser_download_url: URL
        }
        let tag_name: String
        let assets: [Asset]

        var version: String { tag_name.hasPrefix("v") ? String(tag_name.dropFirst()) : tag_name }
        var zip: Asset? { assets.first { $0.name.hasSuffix(".zip") } }
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Only release builds check by themselves: one built from source shouldn't offer to replace itself.
    private static var isReleaseBuild: Bool { Bundle.main.object(forInfoDictionaryKey: "GH5ReleaseBuild") as? Bool ?? false }

    nonisolated static func isNewer(_ version: String, than current: String) -> Bool {
        version.compare(current, options: .numeric) == .orderedDescending
    }

    /// At launch: at most once a day, and silent unless there's something new.
    func checkAtLaunch() {
        let last = UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date ?? .distantPast
        guard Self.isReleaseBuild, automatic, abs(last.timeIntervalSinceNow) > Self.interval else { return }
        check(asked: false)
    }

    func check(asked: Bool) {
        guard !working else { return }
        working = true
        if asked { onMessage?("Checking for updates…") }
        Task {
            defer { working = false }
            do {
                let release = try await latest()
                UserDefaults.standard.set(Date(), forKey: "lastUpdateCheck")
                guard Self.isNewer(release.version, than: Self.currentVersion) else {
                    if asked { await tell("You're up to date", "GH5 Tether \(Self.currentVersion) is the latest version.") }
                    return
                }
                if !asked, UserDefaults.standard.string(forKey: "skippedVersion") == release.version { return }
                guard await offer(release) else { return }
                do { try await install(release) } catch { await explain(error) }
            } catch {
                // Offline on a shoot is normal, so only say so when asked.
                if asked { await tell("Couldn't check for updates", "\(error.localizedDescription) If you use a firewall such as LuLu, allow GH5 Tether to reach GitHub.") }
            }
        }
    }

    private func latest() async throws -> Release {
        var request = URLRequest(url: Self.feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("GitHub didn't answer. Try again later.") }
        return try JSONDecoder().decode(Release.self, from: data)
    }

    /// Runs `body` from the run loop instead of from the current task. A dialog or a quit that blocks inside a main
    /// actor task holds up everything else there: live view would freeze, and quitting would wait forever for the
    /// camera to shut down.
    private static func onRunLoop(_ body: @escaping @MainActor () -> Void) {
        RunLoop.main.perform { MainActor.assumeIsolated { body() } }
    }

    private func answer(to alert: NSAlert) async -> NSApplication.ModalResponse {
        await withCheckedContinuation { done in
            Self.onRunLoop { done.resume(returning: alert.runModal()) }
        }
    }

    private func offer(_ release: Release) async -> Bool {
        let alert = NSAlert()
        alert.messageText = "GH5 Tether \(release.version) is available"
        alert.informativeText = "You have \(Self.currentVersion). Updating downloads the new version and reopens the app."
        alert.addButton(withTitle: "Update")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Skip This Version")
        switch await answer(to: alert) {
        case .alertFirstButtonReturn: return true
        case .alertThirdButtonReturn: UserDefaults.standard.set(release.version, forKey: "skippedVersion"); return false
        default: return false
        }
    }

    private func tell(_ title: String, _ detail: String) async {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        _ = await answer(to: alert)
    }

    private func explain(_ error: Error) async {
        let alert = NSAlert()
        alert.messageText = "Couldn't install the update"
        alert.informativeText = "\(error.localizedDescription)\n\nYou can download it from GitHub instead."
        alert.addButton(withTitle: "Open Download Page")
        alert.addButton(withTitle: "Cancel")
        if await answer(to: alert) == .alertFirstButtonReturn { NSWorkspace.shared.open(Self.releasesPage) }
    }

    private func install(_ release: Release) async throws {
        let app = Bundle.main.bundleURL
        // macOS runs a freshly downloaded app from a read-only copy until it's moved out of Downloads.
        guard !app.path.contains("/AppTranslocation/"), FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            throw Failure("GH5 Tether can't replace itself where it is now. Move it to the Applications folder and try again.")
        }
        guard let zip = release.zip, let digest = zip.digest, digest.hasPrefix("sha256:") else {
            throw Failure("This release has no download that can be verified.")
        }
        onMessage?("Downloading GH5 Tether \(release.version)…")
        let (file, response) = try await URLSession.shared.download(from: zip.browser_download_url)
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("The download failed.") }

        // On the same volume as the app, so the swap is a rename.
        let staging = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        let version = release.version, bundleID = Bundle.main.bundleIdentifier
        let fresh = try await Task.detached {
            try Self.unpack(file, sha256: String(digest.dropFirst("sha256:".count)), into: staging, bundleID: bundleID, version: version)
        }.value

        if isBusy() { onMessage?("The update will install when the camera finishes.") }
        let deadline = Date().addingTimeInterval(5 * 60)
        while isBusy() {
            guard Date() < deadline else { throw Failure("The camera is still busy. Try again when it's finished.") }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        _ = try FileManager.default.replaceItemAt(app, withItemAt: fresh)
        try relaunch(app)
    }

    nonisolated private static func unpack(_ zip: URL, sha256: String, into folder: URL, bundleID: String?, version: String) throws -> URL {
        let actual = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
        guard actual == sha256.lowercased() else { throw Failure("The download doesn't match the one on GitHub.") }
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zip.path, folder.path]
        try ditto.run()
        ditto.waitUntilExit()
        let app = folder.appendingPathComponent("GH5 Tether.app", isDirectory: true)
        guard ditto.terminationStatus == 0, let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == bundleID, info["CFBundleShortVersionString"] as? String == version
        else { throw Failure("The download isn't the expected version of GH5 Tether.") }
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess
        else { throw Failure("The downloaded app is damaged.") }
        return app
    }

    /// Opens the new copy once this one has quit, so only one of them talks to the camera.
    private func relaunch(_ app: URL) throws {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$2\"",
                           "sh", String(ProcessInfo.processInfo.processIdentifier), app.path]
        try shell.run()
        Self.onRunLoop { NSApp.terminate(nil) }
    }
}
