import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

@main
struct Glowforge_StatusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @State private var service = GlowforgeService()

    var body: some Scene {
        MenuBarExtra {
            ContentView()
                .environment(service)
        } label: {
            Image(systemName: "rays")
                .symbolRenderingMode(.hierarchical)
        }
        .menuBarExtraStyle(.window)
    }
}
