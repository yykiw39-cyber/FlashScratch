import AppIntents
import Foundation
import UniformTypeIdentifiers

/// Accepts a screenshot image from Shortcuts, stages it transiently, and opens the scratchpad.
struct OpenScreenshotScratchpadIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Screenshot in FlashScratch"
    static let description: IntentDescription? = IntentDescription(
        "Opens a screenshot on the infinite scratchpad without saving it to your photo library."
    )
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Screenshot", supportedContentTypes: [.image])
    var screenshot: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$screenshot) in FlashScratch")
    }

    init() {}

    func perform() async throws -> some IntentResult {
        let data = (try? await screenshot.data(contentType: .image)) ?? screenshot.data
        try CaptureStorage.writePendingCapture(data: data)
        await MainActor.run {
            NotificationCenter.default.post(name: .flashScratchPendingCaptureDidArrive, object: nil)
        }
        return .result()
    }
}

/// Launches FlashScratch directly into an empty infinite scratchpad canvas.
struct OpenBlankScratchpadIntent: AppIntent {
    static let title: LocalizedStringResource = "Open FlashScratch"
    static let description: IntentDescription? = IntentDescription(
        "Opens a blank infinite scratchpad ready for instant handwriting."
    )
    static let openAppWhenRun: Bool = true

    init() {}

    func perform() async throws -> some IntentResult {
        .result()
    }
}

/// Exposes FlashScratch's zero-setup blank scratchpad action to Shortcuts and Spotlight.
struct FlashScratchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        [
            AppShortcut(
                intent: OpenBlankScratchpadIntent(),
                phrases: [
                    "Open \(.applicationName)",
                    "Start a quick scratchpad in \(.applicationName)"
                ],
                shortTitle: "Open Scratchpad",
                systemImageName: "square.and.pencil"
            )
        ]
    }
}
