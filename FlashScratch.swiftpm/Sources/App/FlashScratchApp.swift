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
                let (stream, continuation) = AsyncStream<Void>.makeStream()
                let token = NotificationCenter.default.addObserver(
                    forName: .flashScratchPendingCaptureDidArrive,
                    object: nil,
                    queue: .main
                ) { _ in
                    continuation.yield(())
                }
                defer {
                    NotificationCenter.default.removeObserver(token)
                    continuation.finish()
                }
                if isViewportReady {
                    store.consumePendingCaptureIfAvailable()
                }
                for await _ in stream {
                    guard isViewportReady else { continue }
                    store.consumePendingCaptureIfAvailable()
                }
            }
        }
    }
}
