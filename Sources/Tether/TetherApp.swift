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
                Button("Import LUT…") { model.luts.importLUT() }
                    .keyboardShortcut("o")
                Button("Show Photos in Finder") { model.session.revealFolder() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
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
