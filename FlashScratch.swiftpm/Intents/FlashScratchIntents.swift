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

    @Parameter(
        title: "Screenshot",
        description: "Screenshot image passed from Shortcuts.",
        supportedContentTypes: [.image],
        requestValueDialog: IntentDialog("请在快捷指令中将此项连接到上一步「截屏」，或手动选取图片"),
        inputConnectionBehavior: .connectToPreviousIntentResult
    )
    var screenshot: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$screenshot) in FlashScratch")
    }

    init() {}

    func perform() async throws -> some IntentResult {
        var data: Data
        if let imageData = try? await screenshot.data(contentType: .image), !imageData.isEmpty {
            data = imageData
        } else if let pngData = try? await screenshot.data(contentType: .png), !pngData.isEmpty {
            data = pngData
        } else {
            data = screenshot.data
        }
        if data.isEmpty, let fileURL = screenshot.fileURL {
            let didStartAccessing = fileURL.startAccessingSecurityScopedResource()
            defer {
                if didStartAccessing {
                    fileURL.stopAccessingSecurityScopedResource()
                }
            }
            if let urlData = try? Data(contentsOf: fileURL) {
                data = urlData
            }
        }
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
        AppShortcut(
            intent: OpenBlankScratchpadIntent(),
            phrases: [
                "Open \(.applicationName)",
                "Start a quick scratchpad in \(.applicationName)"
            ],
            shortTitle: "Open Scratchpad",
            systemImageName: "square.and.pencil"
        )
    }
}
