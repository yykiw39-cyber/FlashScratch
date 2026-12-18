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
            .task {
                let arrivals = NotificationCenter.default.notifications(named: .flashScratchPendingCaptureDidArrive)
                    .map { _ in () }
                for await _ in arrivals {
                    guard isViewportReady else {
                        continue
                    }
                    store.consumePendingCaptureIfAvailable()
                }
            }
        }
    }
}
