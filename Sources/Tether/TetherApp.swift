import AppKit
import SwiftUI

@main
struct TetherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        Window("Tether", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 680)
                .onAppear { model.start() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 1000)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Camera") {
                Button("Take Photo") { model.capture() }
                    .disabled(!model.camera.isLive)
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
                Toggle("Focus Peaking", isOn: Binding(get: { model.peaking }, set: { model.peaking = $0 }))
                Picker("Peaking Color", selection: Binding(get: { model.peakingColor }, set: { model.peakingColor = $0 })) {
                    ForEach(PeakingColor.allCases) { Text($0.title).tag($0) }
                }
                Divider()
                Button("Show Photos in Finder") { model.session.revealFolder() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
            }
            CommandMenu("LUT") {
                LUTCommands(luts: model.luts)
            }
        }
    }
}

extension AppModel {
    static let shared = AppModel()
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
