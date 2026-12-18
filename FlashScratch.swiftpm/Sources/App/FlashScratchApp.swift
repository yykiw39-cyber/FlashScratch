import Foundation
import SwiftUI

private final class NotificationObserverBox: @unchecked Sendable {
    private let lock = NSLock()
    private var token: NSObjectProtocol?

    init(_ token: NSObjectProtocol) {
        self.token = token
    }

    func invalidate() {
        lock.lock()
        let current = token
        token = nil
        lock.unlock()
        if let current {
            NotificationCenter.default.removeObserver(current)
        }
    }

    deinit {
        invalidate()
    }
}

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
                let arrivals = AsyncStream<Void> { continuation in
                    let token = NotificationCenter.default.addObserver(
                        forName: .flashScratchPendingCaptureDidArrive,
                        object: nil,
                        queue: .main
                    ) { _ in
                        continuation.yield()
                    }
                    let box = NotificationObserverBox(token)
                    continuation.onTermination = { _ in
                        box.invalidate()
                    }
                }
                if isViewportReady {
                    store.consumePendingCaptureIfAvailable()
                }
                for await _ in arrivals {
                    if isViewportReady {
                        store.consumePendingCaptureIfAvailable()
                    }
                }
            }
        }
    }
}
