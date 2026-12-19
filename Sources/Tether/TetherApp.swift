import AppKit
import SwiftUI

@main
struct TetherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        Window("GH5 Tether", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 620)
                .onAppear { model.start() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1320, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) { UpdateCommands(updater: model.updater) }
            CommandGroup(before: .toolbar) {
                Button(model.showControls ? "Hide Controls" : "Show Controls") { model.showControls.toggle() }
                    .keyboardShortcut("s", modifiers: [.command, .option])
                Button(model.showStrip ? "Hide Film Strip" : "Show Film Strip") { model.showStrip.toggle() }
                    .keyboardShortcut("f", modifiers: [.command, .option])
                Divider()
                Button("Rotate Live View Right") { model.rotation = model.rotation.next }
                    .keyboardShortcut("r", modifiers: .command)
                Button("Rotate Live View Left") { model.rotation = model.rotation.previous }
                    .keyboardShortcut("r", modifiers: [.command, .option])
                Divider()
            }
            CommandGroup(before: .windowList) {
                Toggle("Client Display", isOn: Binding(
                    get: { model.client.isOpen },
                    set: { _ in model.client.toggle(mainWindow: NSApp.windows.first { $0.identifier?.rawValue == "main" } ?? NSApp.mainWindow) }
                ))
                .keyboardShortcut("d", modifiers: [.command, .shift])
                Divider()
            }
            CommandMenu("Camera") {
                Button("Take Photo") { model.capture() }
                    .disabled(!model.camera.isLive)
                if let battery = model.camera.batteryLevel {
                    Text("Battery \(battery)%")
                }
                Divider()
                Toggle("Lock Settings", isOn: Binding(get: { model.camera.isLocked }, set: { _ in model.toggleLock() }))
                    .keyboardShortcut("l", modifiers: .command)
                    .disabled(!model.camera.isLive)
                Button("White Balance from Gray Card") { model.startGrayCard() }
                    .disabled(!model.camera.isLive || model.camera.isLocked)
                Divider()
                Toggle("Exposure Lock (AE-L)", isOn: Binding(get: { model.camera.exposureLocked }, set: { _ in model.toggleExposureLock() }))
                    .disabled(!model.camera.isLive)
                Toggle("Focus Lock (AF-L)", isOn: Binding(get: { model.camera.focusLocked }, set: { _ in model.toggleFocusLock() }))
                    .disabled(!model.camera.isLive)
                Button("Focus Nearer") { model.nudgeFocus(near: true, coarse: false) }
                    .keyboardShortcut("[", modifiers: [])
                    .disabled(!model.camera.isLive)
                Button("Focus Farther") { model.nudgeFocus(near: false, coarse: false) }
                    .keyboardShortcut("]", modifiers: [])
                    .disabled(!model.camera.isLive)
                Button("Focus Nearer, Big Step") { model.nudgeFocus(near: true, coarse: true) }
                    .keyboardShortcut("[", modifiers: .shift)
                    .disabled(!model.camera.isLive)
                Button("Focus Farther, Big Step") { model.nudgeFocus(near: false, coarse: true) }
                    .keyboardShortcut("]", modifiers: .shift)
                    .disabled(!model.camera.isLive)
                Divider()
                Button("Mark Stack Near Point") { model.markStackNear() }
                    .disabled(!model.camera.isLive || model.stack.isRunning)
                Button("Mark Stack Far Point") { model.markStackFar() }
                    .disabled(!model.camera.isLive || model.stack.isRunning)
                Button(model.stack.isRunning ? "Stop Focus Stack" : "Shoot Focus Stack") { model.toggleStack() }
                    .disabled(!model.camera.isLive)
                Divider()
                Toggle("Review Each Photo", isOn: Binding(get: { model.reviewAfterShot }, set: { model.reviewAfterShot = $0 }))
                Divider()
                Toggle("Focus Peaking", isOn: Binding(get: { model.peaking }, set: { model.peaking = $0 }))
                Picker("Peaking Color", selection: Binding(get: { model.peakingColor }, set: { model.peakingColor = $0 })) {
                    ForEach(PeakingColor.allCases) { Text($0.title).tag($0) }
                }
                Divider()
                Button(model.naming.slug.isEmpty ? "Name Photos by Subject…" : "Change Subject…") { model.naming.ask() }
                    .keyboardShortcut("n")
                Menu("Rate Photo") {
                    ForEach(1...5, id: \.self) { n in
                        Button(String(repeating: "★", count: n)) { model.rate(n) }
                    }
                    Button("No Rating") { model.rate(0) }
                    Button("Reject") { model.rate(Sidecar.reject) }
                }
                Divider()
                Button("Open in \(model.handoff.editor?.name ?? "Editor")") { model.openInEditor() }
                    .keyboardShortcut("e")
                    .disabled(model.handoff.editor == nil)
                Picker("Editor", selection: Binding(get: { model.handoff.editorID }, set: { model.handoff.editorID = $0 })) {
                    ForEach(Editor.installed) { Text($0.name).tag($0.id) }
                }
                if let drop = model.handoff.dropFolder {
                    Button("Stop Copying to “\(drop.lastPathComponent)”") { model.handoff.stopCopying() }
                } else {
                    Button("Copy Each Photo to a Folder…") { model.handoff.chooseDropFolder() }
                }
                Button("Show Photos in Finder") { model.session.revealFolder() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
            }
            CommandMenu("Overlays") {
                Toggle("Histogram", isOn: Binding(get: { model.showHistogram }, set: { model.showHistogram = $0 }))
                Toggle("Clipping Warnings", isOn: Binding(get: { model.showClipping }, set: { model.showClipping = $0 }))
                Toggle("RGB Readout", isOn: Binding(get: { model.showReadout }, set: { model.showReadout = $0 }))
                Divider()
                Toggle("Grid", isOn: Binding(get: { model.showGrid }, set: { model.showGrid = $0 }))
                Divider()
                Toggle("Ghost", isOn: Binding(get: { model.showGhost }, set: { model.showGhost = $0 }))
                Button(model.pinnedShotID == nil ? "Pin Shot as Reference" : "Unpin Reference") { model.togglePin() }
                Picker("Ghost Opacity", selection: Binding(get: { model.ghostOpacity }, set: { model.ghostOpacity = $0 })) {
                    ForEach([0.25, 0.4, 0.6], id: \.self) { Text("\(Int($0 * 100))%").tag($0) }
                }
                Divider()
                Picker("Crop Guide", selection: Binding(get: { model.cropRatio }, set: { model.cropRatio = $0 })) {
                    ForEach(CropRatio.allCases) { Text($0.title).tag($0) }
                }
                Picker("Margins", selection: Binding(get: { model.marginGuide }, set: { model.marginGuide = $0 })) {
                    Text("None").tag(0)
                    Text("5%").tag(5)
                    Text("10%").tag(10)
                }
                Divider()
                Toggle("Template Overlay", isOn: Binding(get: { model.showTemplate }, set: { model.showTemplate = $0 }))
                    .disabled(!model.hasTemplate)
                Button("Choose Template PNG…") { model.chooseTemplate() }
            }
            CommandMenu("LUT") {
                LUTCommands(luts: model.luts)
            }
        }
    }
}

extension AppModel {
    static let shared: AppModel = {
        LegacyInstall.migrate()
        return AppModel()
    }()
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Stop live view and close the camera session cleanly so the camera stays responsive.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let reply = OnceReply()
        Task { @MainActor in
            await AppModel.shared.camera.shutdown()
            reply.send()
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            reply.send()
        }
        return .terminateLater
    }
}

@MainActor
private final class OnceReply {
    private var sent = false
    func send() {
        guard !sent else { return }
        sent = true
        NSApp.reply(toApplicationShouldTerminate: true)
    }
}

/// Under About in the app menu.
struct UpdateCommands: View {
    @ObservedObject var updater: Updater

    var body: some View {
        Button("Check for Updates…") { updater.check(asked: true) }
            .disabled(updater.working)
        Toggle("Check for Updates Automatically", isOn: $updater.automatic)
    }
}

/// The LUT menu in the menu bar: ⌘0 for none, ⌘1–⌘9 for the LUTs in order, then import.
struct LUTCommands: View {
    @ObservedObject var luts: LUTStore

    var body: some View {
        Toggle("No LUT", isOn: binding(nil))
            .keyboardShortcut("0")
        ForEach(Array(luts.items.enumerated()), id: \.element.id) { index, item in
            if index < 9 {
                Toggle(item.name, isOn: binding(item.id))
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
            } else {
                Toggle(item.name, isOn: binding(item.id))
            }
        }
        Divider()
        Button("Import .cube LUT…") { luts.importLUT() }
            .keyboardShortcut("o")
        Button("Show LUT Folder") { luts.revealFolder() }
    }

    private func binding(_ id: String?) -> Binding<Bool> {
        Binding(get: { luts.selectedID == id }, set: { if $0 { luts.select(id) } })
    }
}
