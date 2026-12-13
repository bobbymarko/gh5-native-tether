import Foundation

/// The app's name, as used for its folders.
enum AppFolders {
    static let name = "GH5 Tether"
    static var support: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(name, isDirectory: true)
    }
    static var pictures: URL {
        FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent(name, isDirectory: true)
    }
}

/// While it was being built the app was called Tether, with the identifier com.local.tether. On a Mac that ran that
/// build, carry its settings and its LUTs and overlay template over once. New installs have none of it, so this does
/// nothing for them. Photos already taken stay in ~/Pictures/Tether, where editors may have catalogued them.
enum LegacyInstall {
    static func migrate() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "migratedFromLegacyInstall") else { return }
        defaults.set(true, forKey: "migratedFromLegacyInstall")
        if let old = defaults.persistentDomain(forName: "com.local.tether") {
            for (key, value) in old where !key.hasPrefix("NS") && defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
        let fm = FileManager.default
        let oldSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Tether", isDirectory: true)
        if fm.fileExists(atPath: oldSupport.path), !fm.fileExists(atPath: AppFolders.support.path) {
            try? fm.moveItem(at: oldSupport, to: AppFolders.support)
        }
    }
}
