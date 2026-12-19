import AppKit
import Foundation

/// Names downloads after the subject being shot: `old-pier_001.RW2`, one folder per subject.
@MainActor
final class Naming: ObservableObject {
    /// The subject name as typed, or "" for none (camera file names, straight into the day's folder).
    /// Version 0.1.0 saved it as "product".
    @Published var subject = UserDefaults.standard.string(forKey: "subject") ?? UserDefaults.standard.string(forKey: "product") ?? "" {
        didSet { UserDefaults.standard.set(subject, forKey: "subject"); numbers = [:] }
    }

    /// The camera's file stem → the number given to it, so a RAW and its JPEG share a number.
    private var numbers: [String: Int] = [:]

    /// The subject name made safe for a file name: spaces become dashes, path characters are dropped.
    var slug: String {
        let cleaned = subject.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "-")
            .filter { !"/:\\\0".contains($0) }
        return cleaned.hasPrefix(".") ? String(cleaned.drop(while: { $0 == "." })) : cleaned
    }

    func folder(in day: URL) -> URL {
        slug.isEmpty ? day : day.appendingPathComponent(slug, isDirectory: true)
    }

    /// The file name for a download from the camera, saved into `folder`.
    func fileName(for cameraName: String, in folder: URL) -> String {
        let slug = self.slug
        guard !slug.isEmpty else { return cameraName }
        let stem = (cameraName as NSString).deletingPathExtension
        let ext = (cameraName as NSString).pathExtension
        let number = numbers[stem] ?? nextNumber(in: folder, slug: slug)
        numbers[stem] = number
        let name = String(format: "%@_%03d", slug, number)
        return ext.isEmpty ? name : "\(name).\(ext)"
    }

    /// One more than the highest number already used for this subject in the folder (and its stack folders).
    private func nextNumber(in folder: URL, slug: String) -> Int {
        let prefix = slug + "_"
        var highest = numbers.values.max() ?? 0
        let fm = FileManager.default
        var files = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        // Stacks live one level down, inside the subject folder.
        let subjectFolder = folder.lastPathComponent.hasPrefix("Stack ") ? folder.deletingLastPathComponent() : folder
        for sub in (try? fm.contentsOfDirectory(atPath: subjectFolder.path)) ?? [] where sub.hasPrefix("Stack ") {
            files += (try? fm.contentsOfDirectory(atPath: subjectFolder.appendingPathComponent(sub).path)) ?? []
        }
        files += (try? fm.contentsOfDirectory(atPath: subjectFolder.path)) ?? []
        for file in files where file.hasPrefix(prefix) {
            let digits = (file.dropFirst(prefix.count) as Substring).prefix { $0.isNumber }
            if let n = Int(digits) { highest = max(highest, n) }
        }
        return highest + 1
    }

    /// Asks for a subject name. An empty name goes back to the camera's file names.
    func ask() {
        let alert = NSAlert()
        alert.messageText = "Subject"
        alert.informativeText = "What you're shooting: a person, a place, a product, an event. Photos are named after it, like old-pier_001.RW2, in a folder of their own. Leave it empty to keep the camera's file names."
        let field = NSTextField(string: subject)
        field.placeholderString = "old-pier"
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        subject = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Star ratings and rejects, written as XMP sidecars that Lightroom (`name.xmp`) and darktable (`name.RW2.xmp`) read.
enum Sidecar {
    static let reject = -1

    /// Writes the rating next to the photo. A sidecar that something else wrote (darktable's edits, say) only gets
    /// its rating changed, so nothing else in it is lost.
    static func write(rating: Int, for photo: URL) throws {
        let lightroom = photo.deletingPathExtension().appendingPathExtension("xmp")
        let darktable = photo.appendingPathExtension("xmp")
        for url in [lightroom, darktable] { try write(rating: rating, to: url) }
    }

    private static func write(rating: Int, to url: URL) throws {
        if let existing = try? String(contentsOf: url, encoding: .utf8), !["Tether", AppFolders.name].contains(where: { existing.contains("xmp:CreatorTool=\"\($0)\"") }) {
            try updated(existing, rating: rating).write(to: url, atomically: true, encoding: .utf8)
            return
        }
        let xml = """
        <?xpacket begin="\u{FEFF}" id="W5M0MpCehiHzreSzNTczkc9d"?>
        <x:xmpmeta xmlns:x="adobe:ns:meta/">
         <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
          <rdf:Description rdf:about=""
            xmlns:xmp="http://ns.adobe.com/xap/1.0/"
            xmp:CreatorTool="\(AppFolders.name)"
            xmp:Rating="\(rating)"/>
         </rdf:RDF>
        </x:xmpmeta>
        <?xpacket end="w"?>

        """
        try xml.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Sets xmp:Rating in someone else's sidecar: replaces the attribute or element, or adds the attribute.
    static func updated(_ xml: String, rating: Int) -> String {
        var s = xml
        if let r = s.range(of: #"xmp:Rating="-?\d+""#, options: .regularExpression) {
            s.replaceSubrange(r, with: "xmp:Rating=\"\(rating)\"")
        } else if let r = s.range(of: #"<xmp:Rating>-?\d+</xmp:Rating>"#, options: .regularExpression) {
            s.replaceSubrange(r, with: "<xmp:Rating>\(rating)</xmp:Rating>")
        } else if let r = s.range(of: "<rdf:Description") {
            var insert = " xmp:Rating=\"\(rating)\""
            if !s.contains("xmlns:xmp=") { insert = " xmlns:xmp=\"http://ns.adobe.com/xap/1.0/\"" + insert }
            s.insert(contentsOf: insert, at: r.upperBound)
        }
        return s
    }
}
