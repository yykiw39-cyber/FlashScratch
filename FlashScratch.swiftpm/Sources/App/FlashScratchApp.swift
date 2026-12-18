import SwiftUI

/// Entry point wiring the in-memory scratchpad store to foreground activation and AppIntents capture notifications.
@main
struct FlashScratchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = ScratchpadStore()
    @State private var isViewportReady = false

    var body: some Scene {
        WindowGroup {
            MainScratchpadView(store: store) {
                isViewportReady = true
                store.consumePendingCaptureIfAvailable()
            }
            .onChange(of: scenePhase) { _, newPhase in
                guard newPhase == .active, isViewportReady else {
                    return
                }
                store.consumePendingCaptureIfAvailable()
            }
            .onReceive(NotificationCenter.default.publisher(for: .flashScratchPendingCaptureDidArrive)) { _ in
                guard isViewportReady else {
                    return
                }
                store.consumePendingCaptureIfAvailable()
            }
        }
    }
}
