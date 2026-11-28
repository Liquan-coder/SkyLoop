import AppKit
import SkyLoopCore
import SwiftUI

@main
struct SkyLoopApplication: App {
    @StateObject private var state = AppState()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("SkyLoop") {
            ContentView()
                .environmentObject(state)
                .frame(minWidth: 940, minHeight: 620)
                .onAppear {
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1120, height: 720)
    }
}
