import AppKit
import Foundation
import UniformTypeIdentifiers

/// A 3D LUT ready for Core Image: RGBA float32, red varying fastest.
struct LUTCube {
    let size: Int
    let data: Data
}

enum LUTError: LocalizedError {
    case unsupported(String)
    var errorDescription: String? {
        switch self { case .unsupported(let m): return m }
    }
}

enum LUTParser {
    /// Parses an Adobe/Resolve `.cube` file (3D LUTs only).
    static func parse(_ url: URL) throws -> LUTCube {
        let text = try String(contentsOf: url, encoding: .utf8)
        var size = 0
        var values: [Float] = []
        values.reserveCapacity(33 * 33 * 33 * 4)
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let upper = line.uppercased()
            if upper.hasPrefix("LUT_3D_SIZE") {
                size = Int(line.split(separator: " ").last ?? "") ?? 0
                continue
            }
            if upper.hasPrefix("LUT_1D_SIZE") {
                throw LUTError.unsupported("That's a 1D LUT. GH5 Tether needs a 3D .cube LUT.")
            }
            if let first = line.unicodeScalars.first, CharacterSet.letters.contains(first) { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).compactMap { Float($0) }
            guard parts.count >= 3 else { continue }
            values.append(contentsOf: [parts[0], parts[1], parts[2], 1])
        }
        guard size >= 2, size <= 128 else { throw LUTError.unsupported("The file has no valid LUT_3D_SIZE.") }
        guard values.count == size * size * size * 4 else {
            throw LUTError.unsupported("The file should have \(size * size * size) entries but has \(values.count / 4).")
        }
        return LUTCube(size: size, data: values.withUnsafeBufferPointer { Data(buffer: $0) })
    }
}

enum BuiltInLUTs {
    /// Approximate V-Log L → Rec.709 preview, built from Panasonic's published V-Log curve
    /// and V-Gamut → Rec.709 primaries, with a soft highlight roll-off.
    static func vlogTo709(size: Int = 33) -> LUTCube {
        func vlogToLinear(_ v: Float) -> Float {
            let cut2: Float = 0.181, b: Float = 0.00873, c: Float = 0.241514, d: Float = 0.598206
            return v < cut2 ? (v - 0.125) / 5.6 : powf(10, (v - d) / c) - b
        }
        let m: [[Float]] = [
            [1.806576, -0.695697, -0.110879],
            [-0.170090, 1.305955, -0.135865],
            [-0.025206, -0.154468, 1.179674],
        ]
        func tone(_ x: Float) -> Float {
            let e = max(0, x) * 1.2
            let white: Float = 8
            return e * (1 + e / (white * white)) / (1 + e)
        }
        func encode(_ x: Float) -> Float {
            let v = min(max(x, 0), 1)
            return v <= 0.0031308 ? 12.92 * v : 1.055 * powf(v, 1 / 2.4) - 0.055
        }
        var values: [Float] = []
        values.reserveCapacity(size * size * size * 4)
        let scale = Float(size - 1)
        for bi in 0..<size {
            for gi in 0..<size {
                for ri in 0..<size {
                    let lin = [Float(ri) / scale, Float(gi) / scale, Float(bi) / scale].map(vlogToLinear)
                    let rgb = m.map { row in row[0] * lin[0] + row[1] * lin[1] + row[2] * lin[2] }
                    values.append(contentsOf: rgb.map { encode(tone($0)) } + [1])
                }
            }
        }
        return LUTCube(size: size, data: values.withUnsafeBufferPointer { Data(buffer: $0) })
    }
}

/// The LUT menu: none, the built-in V-Log preview, and any .cube files the user imported.
@MainActor
final class LUTStore: ObservableObject {
    struct Item: Identifiable, Hashable {
        let id: String
        let name: String
        let url: URL?
    }

    static let builtInID = "builtin.vlog709"

    @Published private(set) var items: [Item] = []
    @Published private(set) var selectedID: String?
    var onChange: ((LUTCube?) -> Void)?
    var onError: ((String) -> Void)?

    let folder: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Tether/LUTs", isDirectory: true)

    var selectedName: String? { items.first { $0.id == selectedID }?.name }

    init() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        reload()
        selectedID = UserDefaults.standard.string(forKey: "selectedLUT") ?? Self.builtInID
        if let id = selectedID, !items.contains(where: { $0.id == id }) { selectedID = nil }
    }

    func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let imported = files
            .filter { $0.pathExtension.lowercased() == "cube" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { Item(id: "file." + $0.lastPathComponent, name: $0.deletingPathExtension().lastPathComponent, url: $0) }
        items = [Item(id: Self.builtInID, name: "V-Log → 709", url: nil)] + imported
    }

    /// Applies the current selection (call once at launch).
    func activate() { select(selectedID) }

    func select(_ id: String?) {
        guard let id, let item = items.first(where: { $0.id == id }) else {
            selectedID = nil
            UserDefaults.standard.removeObject(forKey: "selectedLUT")
            onChange?(nil)
            return
        }
        do {
            let cube = try item.url.map(LUTParser.parse) ?? BuiltInLUTs.vlogTo709()
            selectedID = id
            UserDefaults.standard.set(id, forKey: "selectedLUT")
            onChange?(cube)
        } catch {
            onError?("Couldn't load \(item.name): \(error.localizedDescription)")
        }
    }

    func importLUT() {
        let panel = NSOpenPanel()
        panel.title = "Import LUT"
        panel.allowedContentTypes = [UTType(filenameExtension: "cube") ?? .data]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        var last: String?
        for url in panel.urls {
            do {
                _ = try LUTParser.parse(url)
                let dest = folder.appendingPathComponent(url.lastPathComponent)
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.copyItem(at: url, to: dest)
                last = "file." + url.lastPathComponent
            } catch {
                onError?("Couldn't import \(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        reload()
        if let last { select(last) }
    }

    func revealFolder() { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
}
