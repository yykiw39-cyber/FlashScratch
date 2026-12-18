# FlashScratch Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build FlashScratch, an App Store-compliant iPadOS 18.0+ burn-after-reading scratchpad app with Shortcuts/AppIntents screenshot ingestion, a 4-directional infinite PencilKit canvas, GoodNotes-style Apple Pencil ergonomics, movable/scalable sticker insertion preserving existing ink, and one-tap zero-trace destruction.

**Architecture:** The app separates pure-Swift coordinate math (`InfiniteCanvasMath`), world-coordinate undo state (`WorldUndoCoordinator`), temp-capture I/O (`CaptureStorage`), and session state (`ScratchpadStore`) from UIKit/PencilKit rendering (`InfiniteScratchpadRepresentable`) and adaptive SwiftUI controls. A sibling `StickerStageView` behind a transparent `PKCanvasView` syncs pixel-for-pixel via `CGAffineTransform` on `scrollViewDidScroll`/`scrollViewDidZoom`, keeping `PKCanvasView` strokes crisp and avoiding private UIKit subview hierarchy hacks.

**Tech Stack:** Swift 5.9 / 6.0, SwiftUI, UIKit, PencilKit (`PKCanvasView`, `PKToolPicker`, `UIPencilInteraction`), AppIntents (`AppIntent`, `IntentFile`, `AppShortcutsProvider`), PhotosUI (`PhotosPicker`), XCTest, Swift Playgrounds App Playground (`FlashScratch.swiftpm` / `AppleProductTypes`), XcodeGen (`project.yml`), GitHub Actions (`macos-latest`).

**Spec:** [2026-12-18-flash-scratch-design.md](file:///C:/Users/yykiw/.gemini/antigravity/scratch/FlashScratch/docs/superpowers/specs/2026-12-18-flash-scratch-design.md)

## Global Constraints

- Target OS: iPadOS 18.0+ (`IPHONEOS_DEPLOYMENT_TARGET: "18.0"`, `TARGETED_DEVICE_FAMILY: "2"`), supporting full-screen, Split View, iPadOS windowing, and Slide Over (~320pt narrow width, `UIRequiresFullScreen: false`).
- Zero Photo Library write permissions (`NSPhotoLibraryAddUsageDescription` MUST NOT be present in `Info.plist`); temporary image picking uses out-of-process `PhotosPicker`.
- Zero prohibited background modes (`UIBackgroundModes` MUST NOT include `screen-capture`, `audio`, or `voip`), zero private APIs (no programmatic app `suspend`), zero PiP overlays, zero bundled/external `.shortcut` download links.
- No confirmation dialog on tapping `🗑️ 销毁`; tapping immediately wipes all strokes, stickers, selection state, undo/redo stacks, and temporary files.
- Initial `PKCanvasView.drawingPolicy` is `.anyInput` (so App Store reviewers without an Apple Pencil can draw with a finger), auto-switching to `.pencilOnly` on first detected Apple Pencil stroke (plus manual `✏️/🖐️` toggle).
- Pure in-memory session lifecycle: temporary capture files are deleted immediately upon decode; no persistent draft recovery after app termination.
- Host note: Authoring happens on Windows and the user has an iPad without a physical Mac; therefore all app source files live inside `FlashScratch.swiftpm/Sources/` so the user can open `FlashScratch.swiftpm` directly in iPad Swift Playgrounds for live Apple Pencil testing, while `project.yml` + `.github/workflows/ios-ci.yml` (`macos-latest`) provide full `xcodegen` / `xcodebuild test` / `ExtractAppIntentsMetadata` validation and App Store build readiness in the cloud.

## Review Focus

1. **Corrupted, zero-byte, or oversized incoming image (`IntentFile` / pasteboard / `PhotosPicker`)**: Must reject invalid bytes cleanly with a non-blocking toast without wiping an active canvas, and downsample oversized images (`> 4096px` max dimension) to prevent memory pressure → verified in **Task 4** (`CaptureStorageTests`) and **Task 5** (`ScratchpadStoreTests`).
2. **Undo/Redo after repeated top/left origin shifts (`originOffset` drift)**: Writing near the top/left border shifts canvas origin by `+delta`; invoking Undo or Redo afterward must align restored strokes and stickers to the current shifted coordinate frame without jumping → verified in **Task 3** (`WorldUndoCoordinatorTests`).
3. **Stale `pending_capture.tmp` re-consumption on app foreground resume**: Consuming `pending_capture.tmp` must delete the file atomically on read so subsequent background-to-foreground transitions do not re-load or wipe current handwriting → verified in **Task 4** (`CaptureStorageTests`) and **Task 5** (`ScratchpadStoreTests`).
4. **Sticker insertion while panned/zoomed far from `(0, 0)` and degenerate small resizes**: Manual stickers must spawn centered inside the active visible viewport rect (not off-screen at `(0, 0)`), and manual resizing must clamp width and height to `>= 60pt` → verified in **Task 2** (`InfiniteCanvasMathTests`) and **Task 5** (`ScratchpadStoreTests`).
5. **Tapping `🗑️ 销毁` or receiving a Shortcut screenshot mid-sticker-edit**: Must clear `selectedStickerID`, `stickers`, `PKDrawing`, and both undo/redo stacks completely so neither selection handles nor deleted stickers can reappear via Undo → verified in **Task 3** (`WorldUndoCoordinatorTests`) and **Task 5** (`ScratchpadStoreTests`).

---

## File Structure

- `FlashScratch.swiftpm/Package.swift`: Swift Playgrounds App Playground manifest (`swift-tools-version: 5.9`, `AppleProductTypes`, `.iOSApplication`, `.iOS("18.0")`, `.pad`, `Assets.xcassets`, `CustomInfo.plist`).
- `FlashScratch.swiftpm/CustomInfo.plist`: Multitasking (`UIRequiresFullScreen: false`) for iPad Swift Playgrounds.
- `FlashScratch.swiftpm/Sources/Resources/Assets.xcassets/`: Real `1024x1024` `AppIcon.appiconset` + `AccentColor.colorset` (avoids preset icon rejections).
- `project.yml`: XcodeGen specification pointing to `FlashScratch.swiftpm/Sources` for `FlashScratch` iPadOS target and `FlashScratchTests` unit test target.
- `.github/workflows/ios-ci.yml`: GitHub Actions `macos-latest` CI running `xcodegen generate` and `xcodebuild test` on iPad Simulator.
- `FlashScratch/Info.plist`: App metadata for Xcode builds, multitasking flags, no prohibited permissions or background modes.
- `FlashScratch/PrivacyInfo.xcprivacy`: App Store privacy manifest declaring zero tracking and empty accessed API categories.
- `FlashScratch.swiftpm/Sources/Models/StickerImageItem.swift`: Immutable/value model for sticker layers (`id`, `image`, `worldFrame`, `isLocked`).
- `FlashScratch.swiftpm/Sources/Canvas/InfiniteCanvasMath.swift`: Pure coordinate math for 4-directional expansion, viewport-to-world conversion, and sticker framing/clamping.
- `FlashScratch.swiftpm/Sources/Canvas/WorldUndoCoordinator.swift`: World-coordinate `CanvasSnapshot` undo/redo manager compensating for `originOffset` shifts.
- `FlashScratch.swiftpm/Sources/Intents/CaptureStorage.swift`: Image validation/downsampling (`<= 4096px`), atomic temp capture write/consume-and-delete, and change notification.
- `FlashScratch.swiftpm/Sources/Intents/FlashScratchIntents.swift`: `OpenScreenshotScratchpadIntent`, `OpenBlankScratchpadIntent`, and `FlashScratchShortcuts`.
- `FlashScratch.swiftpm/Sources/Store/ScratchpadStore.swift`: `@Observable @MainActor` session state orchestrator.
- `FlashScratch.swiftpm/Sources/Canvas/InfiniteScratchpadRepresentable.swift`: `UIViewRepresentable` wrapping `PKCanvasView`, `PKToolPicker`, `UIPencilInteraction`, `StickerStageView`, and `StickerSelectionOverlayView`.
- `FlashScratch.swiftpm/Sources/Views/TopControlBarView.swift`: Adaptive translucent top capsule supporting full-width and `320pt` Slide Over.
- `FlashScratch.swiftpm/Sources/Views/ShortcutSetupSheetView.swift`: 30-second Shortcuts + AssistiveTouch / Pencil Pro Squeeze / Control Center + Slide Over setup sheet & DRM notice.
- `FlashScratch.swiftpm/Sources/Views/MainScratchpadView.swift`: Top-level SwiftUI composition wiring `PhotosPicker`, pasteboard, toasts, and modal sheet.
- `FlashScratch.swiftpm/Sources/App/FlashScratchApp.swift`: `@main` entry point observing `scenePhase` and pending capture notifications.
- `FlashScratchTests/`: `SmokeTests.swift`, `InfiniteCanvasMathTests.swift`, `WorldUndoCoordinatorTests.swift`, `CaptureStorageTests.swift`, `ScratchpadStoreTests.swift`.
- `docs/superpowers/plans/REVIEW_NOTES.md`: Ready-to-paste App Store Connect Review Notes + Windows/iPad deployment guide.

---

### Task 1: Dual-Compatible Scaffolding (`FlashScratch.swiftpm`, `project.yml`, `Info.plist`, `PrivacyInfo.xcprivacy`, CI)

**Files:**
- Create: `FlashScratch.swiftpm/Package.swift`
- Create: `FlashScratch.swiftpm/CustomInfo.plist`
- Create: `FlashScratch.swiftpm/Sources/Resources/Assets.xcassets/Contents.json`
- Create: `FlashScratch.swiftpm/Sources/Resources/Assets.xcassets/AccentColor.colorset/Contents.json`
- Create: `FlashScratch.swiftpm/Sources/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json`
- Create: `FlashScratch.swiftpm/Sources/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png`
- Create: `FlashScratch.swiftpm/Sources/App/FlashScratchApp.swift`
- Create: `project.yml`
- Create: `FlashScratch/Info.plist`
- Create: `FlashScratch/PrivacyInfo.xcprivacy`
- Create: `.github/workflows/ios-ci.yml`
- Create: `FlashScratchTests/SmokeTests.swift`

**Interfaces:**
- Consumes: None
- Produces: Dual-compatible project layout: iPad Swift Playgrounds directly runnable package (`FlashScratch.swiftpm/`) AND XcodeGen + GitHub Actions macOS CI (`project.yml` + `.github/workflows/ios-ci.yml`) targeting `FlashScratch` (iPadOS 18.0+) and `FlashScratchTests` (`XCTest`).

- [ ] **Step 1: Write `FlashScratchTests/SmokeTests.swift` checking `Info.plist` prohibited keys and deployment config**

```swift
import XCTest

final class SmokeTests: XCTestCase {
    func testMainBundleOmitsPhotoWriteAndBackgroundScreenCapture() throws {
        let info = Bundle.main.infoDictionary ?? [:]
        XCTAssertNil(info["NSPhotoLibraryAddUsageDescription"])
        let bgModes = info["UIBackgroundModes"] as? [String] ?? []
        XCTAssertFalse(bgModes.contains("screen-capture"))
        XCTAssertFalse(bgModes.contains("audio"))
    }
}
```

- [ ] **Step 2: Create `FlashScratch.swiftpm/` package structure, XcodeGen `project.yml`, plist/privacy manifests, CI workflow, and minimal `FlashScratchApp.swift`**
  - `FlashScratch.swiftpm/Package.swift`: Use `// swift-tools-version: 5.9`, import `PackageDescription` and `AppleProductTypes`, declare `.iOS("18.0")`, `.iOSApplication(name: "FlashScratch", targets: ["AppModule"], bundleIdentifier: "com.flashscratch.app", teamIdentifier: "", displayVersion: "1.0", bundleVersion: "1", appIcon: .asset("AppIcon"), accentColor: .asset("AccentColor"), supportedDeviceFamilies: [.pad], supportedInterfaceOrientations: [.portrait, .landscapeRight, .landscapeLeft, .portraitUpsideDown(.when(deviceFamilies: [.pad]))], additionalInfoPlistContentFilePath: "CustomInfo.plist")`, and `.executableTarget(name: "AppModule", path: "Sources", resources: [.process("Resources/Assets.xcassets")])`.
  - `FlashScratch.swiftpm/Sources/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png`: Generate a real valid `1024x1024` minimalist PNG icon (clean rounded slate/paper + pencil motif) so Swift Playgrounds loads a valid asset icon cleanly.
  - `FlashScratch.swiftpm/CustomInfo.plist` & `FlashScratch/Info.plist`: Include `UIRequiresFullScreen: false` (and `UIApplicationSceneManifest`, `UILaunchScreen`, `UISupportedInterfaceOrientations~ipad` in `FlashScratch/Info.plist`). Strictly omit `NSPhotoLibraryAddUsageDescription` and `UIBackgroundModes`.
  - `FlashScratch/PrivacyInfo.xcprivacy`: Set `NSPrivacyTracking: false`, empty `NSPrivacyCollectedDataTypes`, empty `NSPrivacyAccessedAPITypes`.
  - `project.yml`: Set `deploymentTarget: iOS: "18.0"`, `TARGETED_DEVICE_FAMILY: "2"`, `SWIFT_VERSION: "6.0"`, `GENERATE_INFOPLIST_FILE: NO`, `INFOPLIST_FILE: FlashScratch/Info.plist`, `CODE_SIGN_STYLE: Automatic`, sources pointing to `FlashScratch.swiftpm/Sources`, and add `FlashScratchTests` with `TEST_HOST` pointing to `FlashScratch`.
  - `.github/workflows/ios-ci.yml`: Trigger on `push` / `pull_request` on `macos-latest`, install `xcodegen`, run `xcodegen generate`, and execute `xcodebuild test` against iPad Simulator.
  - `FlashScratch.swiftpm/Sources/App/FlashScratchApp.swift`: Minimal `@main struct FlashScratchApp: App` rendering `Text("FlashScratch")` placeholder inside `WindowGroup`.

- [ ] **Step 3: Validate generated files locally (XML plist syntax, PNG dimensions, Package.swift structure) and prepare macOS CI test command**
  Note: On Windows host, verify `CustomInfo.plist`, `FlashScratch/Info.plist`, and `PrivacyInfo.xcprivacy` are valid XML, verify `AppIcon.png` is valid `1024x1024` PNG, and verify `project.yml` paths match `FlashScratch.swiftpm/Sources/`. On macOS/CI: `xcodegen generate && xcodebuild test -project FlashScratch.xcodeproj -scheme FlashScratch -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:FlashScratchTests/SmokeTests` -> Expected `** TEST SUCCEEDED **`.

- [ ] **Step 4: Commit**

```bash
git add FlashScratch.swiftpm project.yml FlashScratch/Info.plist FlashScratch/PrivacyInfo.xcprivacy .github/workflows/ios-ci.yml FlashScratchTests/SmokeTests.swift
git commit -m "chore: scaffold dual-compatible Swift Playgrounds and XcodeGen project"
```

---

### Task 2: `StickerImageItem` & `InfiniteCanvasMath` (4-Directional Expansion & Sticker Framing)

**Files:**
- Create: `FlashScratch.swiftpm/Sources/Models/StickerImageItem.swift`
- Create: `FlashScratch.swiftpm/Sources/Canvas/InfiniteCanvasMath.swift`
- Test: `FlashScratchTests/InfiniteCanvasMathTests.swift`

**Interfaces:**
- Consumes: None
- Produces:
  - `struct StickerImageItem: Identifiable, Equatable`: `id: UUID`, `image: UIImage`, `worldFrame: CGRect`, `isLocked: Bool`
  - `struct CanvasExpansionResult: Equatable`: `newContentSize: CGSize`, `newContentOffset: CGPoint`, `originDelta: CGPoint`
  - `enum InfiniteCanvasMath`:
    - `static let initialCanvasSize = CGSize(width: 4000, height: 4000)`
    - `static let edgeThreshold: CGFloat = 600`
    - `static let expansionChunk: CGFloat = 1200`
    - `static let minZoomScale: CGFloat = 0.2`
    - `static let maxZoomScale: CGFloat = 5.0`
    - `static let minimumStickerDimension: CGFloat = 60`
    - `static func initialCenteredContentOffset(canvasSize: CGSize, viewportSize: CGSize, zoomScale: CGFloat) -> CGPoint`
    - `static func expandIfNeeded(contentOffset: CGPoint, contentSize: CGSize, viewportSize: CGSize, zoomScale: CGFloat) -> CanvasExpansionResult?`
    - `static func centeredStickerFrame(imageSize: CGSize, visibleWorldRect: CGRect, fillRatio: CGFloat) -> CGRect`
    - `static func clampedStickerFrame(_ proposed: CGRect, aspectRatio: CGFloat?) -> CGRect`
    - `static func visibleWorldRect(contentOffset: CGPoint, viewportSize: CGSize, zoomScale: CGFloat) -> CGRect`
    - `static func worldToScreen(_ rect: CGRect, contentOffset: CGPoint, zoomScale: CGFloat) -> CGRect`

- [ ] **Step 1: Write failing tests in `FlashScratchTests/InfiniteCanvasMathTests.swift`**

```swift
import XCTest
@testable import FlashScratch

final class InfiniteCanvasMathTests: XCTestCase {
    func testExpandRightAndDownLeavesOriginDeltaZero() {
        let size = CGSize(width: 4000, height: 4000)
        let viewport = CGSize(width: 1000, height: 800)
        // Right edge: unscaled maxX = (3000 + 1000) / 1.0 = 4000 -> within 600pt of 4000
        let result = InfiniteCanvasMath.expandIfNeeded(
            contentOffset: CGPoint(x: 2600, y: 2800),
            contentSize: size,
            viewportSize: viewport,
            zoomScale: 1.0
        )
        XCTAssertEqual(result?.originDelta, .zero)
        XCTAssertEqual(result?.newContentSize, CGSize(width: 5200, height: 5200))
        XCTAssertEqual(result?.newContentOffset, CGPoint(x: 2600, y: 2800))
    }

    func testExpandLeftAndUpShiftsOriginAndContentOffsetByScaledChunk() {
        let size = CGSize(width: 4000, height: 4000)
        let viewport = CGSize(width: 1000, height: 800)
        let result = InfiniteCanvasMath.expandIfNeeded(
            contentOffset: CGPoint(x: 200, y: 150),
            contentSize: size,
            viewportSize: viewport,
            zoomScale: 2.0
        )
        // Unscaled x = 100 < 600, unscaled y = 75 < 600 -> expand left & top by 1200pt
        XCTAssertEqual(result?.originDelta, CGPoint(x: 1200, y: 1200))
        XCTAssertEqual(result?.newContentSize, CGSize(width: 5200, height: 5200))
        // contentOffset shifts by originDelta * zoomScale so viewport stays visually stationary
        XCTAssertEqual(result?.newContentOffset, CGPoint(x: 2600, y: 2550))
    }

    func testCenteredStickerFrameRespectsVisibleRectAndAspectRatio() {
        let visible = CGRect(x: 1500, y: 1800, width: 1000, height: 800)
        let frame = InfiniteCanvasMath.centeredStickerFrame(
            imageSize: CGSize(width: 2000, height: 1000),
            visibleWorldRect: visible,
            fillRatio: 0.6
        )
        XCTAssertEqual(frame.width, 600, accuracy: 0.01)
        XCTAssertEqual(frame.height, 300, accuracy: 0.01)
        XCTAssertEqual(frame.midX, visible.midX, accuracy: 0.01)
        XCTAssertEqual(frame.midY, visible.midY, accuracy: 0.01)
    }

    func testClampedStickerFramePreventsDegenerateSub60PtSize() {
        let clamped = InfiniteCanvasMath.clampedStickerFrame(
            CGRect(x: 100, y: 100, width: 12, height: 8),
            aspectRatio: 2.0
        )
        XCTAssertGreaterThanOrEqual(clamped.width, 60)
        XCTAssertGreaterThanOrEqual(clamped.height, 60)
        XCTAssertEqual(clamped.width / clamped.height, 2.0, accuracy: 0.01)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**
  Run: `xcodebuild test -project FlashScratch.xcodeproj -scheme FlashScratch -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:FlashScratchTests/InfiniteCanvasMathTests`
  Expected: FAIL with missing `InfiniteCanvasMath` / `StickerImageItem`.

- [ ] **Step 3: Implement `FlashScratch.swiftpm/Sources/Models/StickerImageItem.swift` and `FlashScratch.swiftpm/Sources/Canvas/InfiniteCanvasMath.swift`**
  - In `StickerImageItem.swift`: compare `id`, `worldFrame`, `isLocked`, and `image.pngData()` or identity `image === rhs.image` in `Equatable` (use `lhs.id == rhs.id && lhs.worldFrame == rhs.worldFrame && lhs.isLocked == rhs.isLocked && lhs.image === rhs.image` so `Equatable` is $O(1)$ without PNG encoding).
  - In `InfiniteCanvasMath.swift`: convert `contentOffset` and `viewportSize` into unscaled world units (`unscaledOrigin = contentOffset / zoomScale`, `unscaledViewport = viewportSize / zoomScale`), test proximity `< edgeThreshold` on each of the 4 edges independently, accumulate `originDelta` for left/top expansions, grow `contentSize` (`expansionChunk` per triggered edge), and compute `newContentOffset = CGPoint(x: contentOffset.x + originDelta.x * zoomScale, y: contentOffset.y + originDelta.y * zoomScale)`. Guard `zoomScale > 0` and zero `imageSize`.

- [ ] **Step 4: Run `InfiniteCanvasMathTests` to verify pass**
  Run: `xcodebuild test -project FlashScratch.xcodeproj -scheme FlashScratch -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:FlashScratchTests/InfiniteCanvasMathTests`
  Expected: `** TEST SUCCEEDED **` with all 4 tests passing.

- [ ] **Step 5: Commit**

```bash
git add FlashScratch.swiftpm/Sources/Models/StickerImageItem.swift FlashScratch.swiftpm/Sources/Canvas/InfiniteCanvasMath.swift FlashScratchTests/InfiniteCanvasMathTests.swift
git commit -m "feat: add StickerImageItem and InfiniteCanvasMath for 4-way expansion"
```

---

### Task 3: `WorldUndoCoordinator` (Unified World-Coordinate Undo/Redo Stack)

**Files:**
- Create: `FlashScratch.swiftpm/Sources/Canvas/WorldUndoCoordinator.swift`
- Test: `FlashScratchTests/WorldUndoCoordinatorTests.swift`

**Interfaces:**
- Consumes: `StickerImageItem` (Task 2)
- Produces:
  - `struct CanvasSnapshot: Equatable`: `drawing: PKDrawing`, `originOffset: CGPoint`, `stickers: [StickerImageItem]`
  - `@MainActor final class WorldUndoCoordinator`:
    - `static let maxHistoryDepth = 40`
    - `var canUndo: Bool { get }`
    - `var canRedo: Bool { get }`
    - `init(initialSnapshot: CanvasSnapshot)`
    - `func recordCommit(_ snapshot: CanvasSnapshot)` (ignores no-op duplicates, trims stack at `maxHistoryDepth`, clears redo stack)
    - `func undo(currentOriginOffset: CGPoint) -> CanvasSnapshot?` (returns snapshot translated into `currentOriginOffset` space)
    - `func redo(currentOriginOffset: CGPoint) -> CanvasSnapshot?` (returns snapshot translated into `currentOriginOffset` space)
    - `func reset(with snapshot: CanvasSnapshot)` (clears both undo and redo stacks with a new root snapshot)

- [ ] **Step 1: Write failing tests in `FlashScratchTests/WorldUndoCoordinatorTests.swift`**

```swift
import XCTest
import PencilKit
@testable import FlashScratch

@MainActor
final class WorldUndoCoordinatorTests: XCTestCase {
    private func makeStrokeDrawing(at point: CGPoint) -> PKDrawing {
        let ink = PKInk(.pen, color: .black)
        let points = [
            PKStrokePoint(location: point, timeOffset: 0, size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2),
            PKStrokePoint(location: CGPoint(x: point.x + 20, y: point.y + 20), timeOffset: 0.1, size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        ]
        let path = PKStrokePath(controlPoints: points, creationDate: Date())
        return PKDrawing(strokes: [PKStroke(ink: ink, path: path)])
    }

    func testUndoAndRedoTranslateCoordinatesAfterOriginShift() {
        let image = UIImage(systemName: "star")!
        let sticker0 = StickerImageItem(id: UUID(), image: image, worldFrame: CGRect(x: 500, y: 500, width: 100, height: 100), isLocked: true)
        let s0 = CanvasSnapshot(drawing: PKDrawing(), originOffset: .zero, stickers: [sticker0])
        let s1 = CanvasSnapshot(drawing: makeStrokeDrawing(at: CGPoint(x: 300, y: 400)), originOffset: .zero, stickers: [sticker0])

        let coordinator = WorldUndoCoordinator(initialSnapshot: s0)
        coordinator.recordCommit(s1)

        // Canvas expanded left+up by (1200, 1200); user then adds another state at new origin
        let currentOffset = CGPoint(x: 1200, y: 1200)
        let s2 = CanvasSnapshot(drawing: makeStrokeDrawing(at: CGPoint(x: 1500, y: 1600)), originOffset: currentOffset, stickers: [
            StickerImageItem(id: sticker0.id, image: image, worldFrame: CGRect(x: 1700, y: 1700, width: 100, height: 100), isLocked: true)
        ])
        coordinator.recordCommit(s2)

        let undone = coordinator.undo(currentOriginOffset: currentOffset)
        XCTAssertEqual(undone?.stickers.first?.worldFrame.origin, CGPoint(x: 1700, y: 1700))
        XCTAssertEqual(undone?.drawing.strokes.first?.path[0].location.x ?? -1, 1500, accuracy: 0.5)
        XCTAssertEqual(undone?.drawing.strokes.first?.path[0].location.y ?? -1, 1600, accuracy: 0.5)

        let redone = coordinator.redo(currentOriginOffset: currentOffset)
        XCTAssertEqual(redone?.stickers.first?.worldFrame.origin, CGPoint(x: 1700, y: 1700))
    }

    func testResetClearsAllUndoAndRedoHistory() {
        let empty = CanvasSnapshot(drawing: PKDrawing(), originOffset: .zero, stickers: [])
        let coordinator = WorldUndoCoordinator(initialSnapshot: empty)
        coordinator.recordCommit(CanvasSnapshot(drawing: makeStrokeDrawing(at: CGPoint(x: 10, y: 10)), originOffset: .zero, stickers: []))
        _ = coordinator.undo(currentOriginOffset: .zero)
        XCTAssertTrue(coordinator.canRedo)

        coordinator.reset(with: empty)
        XCTAssertFalse(coordinator.canUndo)
        XCTAssertFalse(coordinator.canRedo)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**
  Run: `xcodebuild test -project FlashScratch.xcodeproj -scheme FlashScratch -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:FlashScratchTests/WorldUndoCoordinatorTests`
  Expected: FAIL with missing `WorldUndoCoordinator`.

- [ ] **Step 3: Implement `FlashScratch.swiftpm/Sources/Canvas/WorldUndoCoordinator.swift`**
  - Keep `undoStack: [CanvasSnapshot]` (holding current snapshot at `.last`, root snapshot at `.first`) and `redoStack: [CanvasSnapshot]`.
  - When `undo(currentOriginOffset:)` runs (`undoStack.count > 1`): pop `current` to `redoStack`, take `target = undoStack.last!`, compute `shift = CGPoint(x: currentOriginOffset.x - target.originOffset.x, y: currentOriginOffset.y - target.originOffset.y)`, return `CanvasSnapshot(drawing: target.drawing.transformed(using: CGAffineTransform(translationX: shift.x, y: shift.y)), originOffset: currentOriginOffset, stickers: shiftedStickers)`. Mirror identically for `redo(currentOriginOffset:)`.
  - When `undoStack.count > maxHistoryDepth + 1`, remove oldest element (`removeFirst()`).

- [ ] **Step 4: Run `WorldUndoCoordinatorTests` to verify pass**
  Run: `xcodebuild test -project FlashScratch.xcodeproj -scheme FlashScratch -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:FlashScratchTests/WorldUndoCoordinatorTests`
  Expected: `** TEST SUCCEEDED **` with all tests passing.

- [ ] **Step 5: Commit**

```bash
git add FlashScratch.swiftpm/Sources/Canvas/WorldUndoCoordinator.swift FlashScratchTests/WorldUndoCoordinatorTests.swift
git commit -m "feat: add WorldUndoCoordinator with originOffset-compensated undo/redo"
```

---

### Task 4: `CaptureStorage` & `FlashScratchIntents` (AppIntents & Zero-Trace Temp File Lifecycle)

**Files:**
- Create: `FlashScratch.swiftpm/Sources/Intents/CaptureStorage.swift`
- Create: `FlashScratch.swiftpm/Sources/Intents/FlashScratchIntents.swift`
- Test: `FlashScratchTests/CaptureStorageTests.swift`

**Interfaces:**
- Consumes: None
- Produces:
  - `extension Notification.Name { static let flashScratchPendingCaptureDidArrive: Notification.Name }`
  - `enum CaptureStorageError: Error, Equatable { case emptyData, invalidImageData, writeFailed }`
  - `enum CaptureStorage`:
    - `static let maxImagePixelDimension: CGFloat = 4096`
    - `static func tempFileURL(in directory: URL = FileManager.default.temporaryDirectory) -> URL`
    - `static func writePendingCapture(data: Data, in directory: URL = FileManager.default.temporaryDirectory) throws`
    - `static func consumePendingCapture(in directory: URL = FileManager.default.temporaryDirectory) -> UIImage?`
    - `static func decodeAndDownsample(data: Data, maxDimension: CGFloat = maxImagePixelDimension) -> UIImage?`
    - `static func purgeTemporaryCaptures(in directory: URL = FileManager.default.temporaryDirectory)`
  - `struct OpenScreenshotScratchpadIntent: AppIntent` (`openAppWhenRun = true`, `@Parameter var screenshot: IntentFile`)
  - `struct OpenBlankScratchpadIntent: AppIntent` (`openAppWhenRun = true`)
  - `struct FlashScratchShortcuts: AppShortcutsProvider`

- [ ] **Step 1: Write failing tests in `FlashScratchTests/CaptureStorageTests.swift`**

```swift
import XCTest
import UIKit
@testable import FlashScratch

final class CaptureStorageTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testWriteAndConsumeDeletesFileImmediatelyAfterFirstRead() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 100))
        let imgData = renderer.pngData { ctx in
            UIColor.blue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        }
        try CaptureStorage.writePendingCapture(data: imgData, in: tempDir)
        let firstRead = CaptureStorage.consumePendingCapture(in: tempDir)
        XCTAssertNotNil(firstRead)
        XCTAssertFalse(FileManager.default.fileExists(atPath: CaptureStorage.tempFileURL(in: tempDir).path))

        // Second consume (simulating foreground re-entry) must return nil
        XCTAssertNil(CaptureStorage.consumePendingCapture(in: tempDir))
    }

    func testWriteRejectsEmptyAndCorruptedData() {
        XCTAssertThrowsError(try CaptureStorage.writePendingCapture(data: Data(), in: tempDir)) { error in
            XCTAssertEqual(error as? CaptureStorageError, .emptyData)
        }
        XCTAssertThrowsError(try CaptureStorage.writePendingCapture(data: Data([0x00, 0xFF, 0x13]), in: tempDir)) { error in
            XCTAssertEqual(error as? CaptureStorageError, .invalidImageData)
        }
    }

    func testDecodeAndDownsampleCapsLargeImagesAtMaxDimension() {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 5000, height: 2500))
        let data = renderer.pngData { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 5000, height: 2500))
        }
        let decoded = CaptureStorage.decodeAndDownsample(data: data, maxDimension: 1000)
        XCTAssertNotNil(decoded)
        let pixelWidth = (decoded?.size.width ?? 0) * (decoded?.scale ?? 1)
        let pixelHeight = (decoded?.size.height ?? 0) * (decoded?.scale ?? 1)
        XCTAssertLessThanOrEqual(max(pixelWidth, pixelHeight), 1000)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**
  Run: `xcodebuild test -project FlashScratch.xcodeproj -scheme FlashScratch -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:FlashScratchTests/CaptureStorageTests`
  Expected: FAIL with missing `CaptureStorage`.

- [ ] **Step 3: Implement `FlashScratch.swiftpm/Sources/Intents/CaptureStorage.swift` and `FlashScratch.swiftpm/Sources/Intents/FlashScratchIntents.swift`**
  - In `CaptureStorage.swift`: use `ImageIO` (`CGImageSourceCreateWithData` + `CGImageSourceCreateThumbnailAtIndex` with `kCGImageSourceThumbnailMaxPixelSize` when pixel dimensions exceed `maxDimension`) so corrupted bytes fail fast without inflating uncompressed bitmaps. `consumePendingCapture` uses `defer { try? FileManager.default.removeItem(at: url) }`.
  - In `FlashScratchIntents.swift`: `OpenScreenshotScratchpadIntent` reads `let data = (try? await screenshot.data(contentType: .image)) ?? screenshot.data`, writes via `CaptureStorage.writePendingCapture(data:)`, posts `.flashScratchPendingCaptureDidArrive` on `MainActor`, and returns `.result()`. `OpenBlankScratchpadIntent` has `openAppWhenRun = true` and returns `.result()`. `FlashScratchShortcuts` registers `AppShortcut` for `OpenBlankScratchpadIntent`.

- [ ] **Step 4: Run `CaptureStorageTests` to verify pass**
  Run: `xcodebuild test -project FlashScratch.xcodeproj -scheme FlashScratch -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:FlashScratchTests/CaptureStorageTests`
  Expected: `** TEST SUCCEEDED **` with all 3 tests passing.

- [ ] **Step 5: Commit**

```bash
git add FlashScratch.swiftpm/Sources/Intents/CaptureStorage.swift FlashScratch.swiftpm/Sources/Intents/FlashScratchIntents.swift FlashScratchTests/CaptureStorageTests.swift
git commit -m "feat: add CaptureStorage and AppIntents for zero-trace screenshot intake"
```

---

### Task 5: `ScratchpadStore` (Pure In-Memory Session & Sticker Lifecycle)

**Files:**
- Create: `FlashScratch.swiftpm/Sources/Store/ScratchpadStore.swift`
- Test: `FlashScratchTests/ScratchpadStoreTests.swift`

**Interfaces:**
- Consumes: `StickerImageItem` (Task 2), `InfiniteCanvasMath` (Task 2), `WorldUndoCoordinator` (Task 3), `CaptureStorage` (Task 4)
- Produces:
  - `@Observable @MainActor final class ScratchpadStore`:
    - `var stickers: [StickerImageItem]`
    - `var selectedStickerID: UUID?`
    - `var drawing: PKDrawing`
    - `var originOffset: CGPoint`
    - `var pencilOnlyMode: Bool`
    - `var pencilDetectedToastShown: Bool`
    - `var resetGeneration: UUID` (triggers scroll/zoom reset on full clear or incoming capture)
    - `var latestViewportSize: CGSize` (updated by `MainScratchpadView` layout, defaults to `CGSize(width: 1024, height: 768)`)
    - `var pendingStickerFocusID: UUID?`
    - `var toastMessage: String?`
    - `var canClear: Bool { get }`
    - `var canUndo: Bool { get }`
    - `var canRedo: Bool { get }`
    - `func loadIncomingCapture(_ image: UIImage, viewportSize: CGSize? = nil)`
    - `func consumePendingCaptureIfAvailable(viewportSize: CGSize? = nil)`
    - `func insertSticker(_ image: UIImage, visibleWorldRect: CGRect)`
    - `func updateStickerFrame(id: UUID, worldFrame: CGRect, commitToUndo: Bool)`
    - `func selectSticker(id: UUID?)`
    - `func commitStickerSelection()`
    - `func deleteSticker(id: UUID)`
    - `func commitDrawingChange(_ newDrawing: PKDrawing)`
    - `func applyOriginExpansion(delta: CGPoint)`
    - `func registerPencilStrokeIfNeeded()`
    - `func togglePencilOnlyMode()`
    - `func undo()`
    - `func redo()`
    - `func clearAll()`

- [ ] **Step 1: Write failing tests in `FlashScratchTests/ScratchpadStoreTests.swift`**

```swift
import XCTest
import PencilKit
@testable import FlashScratch

@MainActor
final class ScratchpadStoreTests: XCTestCase {
    private func sampleImage(width: Int = 400, height: Int = 300) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height))
        return renderer.image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private func sampleStroke() -> PKDrawing {
        let ink = PKInk(.pen, color: .black)
        let pts = [
            PKStrokePoint(location: CGPoint(x: 10, y: 10), timeOffset: 0, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2),
            PKStrokePoint(location: CGPoint(x: 40, y: 40), timeOffset: 0.1, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        ]
        return PKDrawing(strokes: [PKStroke(ink: ink, path: PKStrokePath(controlPoints: pts, creationDate: Date()))])
    }

    func testInsertStickerPreservesExistingInkAndSelectsNewSticker() {
        let store = ScratchpadStore()
        store.commitDrawingChange(sampleStroke())
        let visible = CGRect(x: 1500, y: 1600, width: 1000, height: 800)

        store.insertSticker(sampleImage(), visibleWorldRect: visible)

        XCTAssertEqual(store.drawing.strokes.count, 1)
        XCTAssertEqual(store.stickers.count, 1)
        XCTAssertEqual(store.selectedStickerID, store.stickers.first?.id)
        XCTAssertEqual(store.stickers.first?.isLocked, false)
        XCTAssertEqual(store.stickers.first?.worldFrame.midX ?? 0, visible.midX, accuracy: 0.5)
    }

    func testIncomingCaptureOverwritesCanvasAndResetsUndoStack() {
        let store = ScratchpadStore()
        store.commitDrawingChange(sampleStroke())
        store.insertSticker(sampleImage(), visibleWorldRect: CGRect(x: 0, y: 0, width: 1000, height: 800))

        store.loadIncomingCapture(sampleImage(width: 1200, height: 900), viewportSize: CGSize(width: 1000, height: 800))

        XCTAssertTrue(store.drawing.strokes.isEmpty)
        XCTAssertEqual(store.stickers.count, 1)
        XCTAssertEqual(store.stickers.first?.isLocked, true)
        XCTAssertNil(store.selectedStickerID)
        XCTAssertFalse(store.canUndo)
    }

    func testClearAllMidStickerEditLeavesZeroStickersZeroInkZeroUndo() {
        let store = ScratchpadStore()
        store.commitDrawingChange(sampleStroke())
        store.insertSticker(sampleImage(), visibleWorldRect: CGRect(x: 1500, y: 1500, width: 800, height: 600))
        XCTAssertNotNil(store.selectedStickerID)

        store.clearAll()

        XCTAssertTrue(store.stickers.isEmpty)
        XCTAssertTrue(store.drawing.strokes.isEmpty)
        XCTAssertNil(store.selectedStickerID)
        XCTAssertFalse(store.canClear)
        XCTAssertFalse(store.canUndo)
        XCTAssertFalse(store.canRedo)
        XCTAssertNotNil(store.toastMessage)
    }

    func testUpdateStickerFrameClampsMinimumSize() {
        let store = ScratchpadStore()
        store.insertSticker(sampleImage(width: 400, height: 200), visibleWorldRect: CGRect(x: 1500, y: 1500, width: 800, height: 600))
        let id = store.stickers[0].id
        store.updateStickerFrame(id: id, worldFrame: CGRect(x: 1500, y: 1500, width: 10, height: 5), commitToUndo: true)

        XCTAssertGreaterThanOrEqual(store.stickers[0].worldFrame.width, 60)
        XCTAssertGreaterThanOrEqual(store.stickers[0].worldFrame.height, 60)
    }

    func testRegisterPencilStrokeAutoEnablesPencilOnlyModeOnce() {
        let store = ScratchpadStore()
        XCTAssertFalse(store.pencilOnlyMode)
        store.registerPencilStrokeIfNeeded()
        XCTAssertTrue(store.pencilOnlyMode)
        store.togglePencilOnlyMode()
        XCTAssertFalse(store.pencilOnlyMode)
        // Must not force back on if user intentionally toggled back to finger drawing
        store.registerPencilStrokeIfNeeded()
        XCTAssertFalse(store.pencilOnlyMode)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**
  Run: `xcodebuild test -project FlashScratch.xcodeproj -scheme FlashScratch -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:FlashScratchTests/ScratchpadStoreTests`
  Expected: FAIL with missing `ScratchpadStore`.

- [ ] **Step 3: Implement `FlashScratch.swiftpm/Sources/Store/ScratchpadStore.swift`**
  - Manage `undoCoordinator` initialized with an empty `CanvasSnapshot`.
  - `loadIncomingCapture`: reset `originOffset = .zero`, place locked screenshot centered around `(initialCanvasSize.width / 2, initialCanvasSize.height / 2)` sized to fit `viewportSize ?? latestViewportSize` comfortably (`fillRatio: 0.78`), clear `drawing` and `selectedStickerID`, call `undoCoordinator.reset(...)`, update `resetGeneration = UUID()`.
  - `updateStickerFrame`: clamp `worldFrame` via `InfiniteCanvasMath.clampedStickerFrame(worldFrame, aspectRatio: item.image.size.height > 0 ? item.image.size.width / item.image.size.height : nil)` before storing and optionally pushing to `undoCoordinator`.
  - `consumePendingCaptureIfAvailable`: read `CaptureStorage.consumePendingCapture()`, and if non-nil call `loadIncomingCapture(image, viewportSize: viewportSize)`.
  - `insertSticker`: auto-lock any previously selected sticker, compute frame via `InfiniteCanvasMath.centeredStickerFrame(..., fillRatio: 0.6)`, append unlocked `StickerImageItem`, set `selectedStickerID`, commit snapshot to `undoCoordinator`.
  - `clearAll`: clear `stickers`, `selectedStickerID`, `drawing`, reset `originOffset = .zero`, reset `undoCoordinator`, purge `CaptureStorage.purgeTemporaryCaptures()`, update `resetGeneration`, set `toastMessage = "已销毁（点左上角返回课件，或划走侧拉窗）"`.

- [ ] **Step 4: Run `ScratchpadStoreTests` to verify pass**
  Run: `xcodebuild test -project FlashScratch.xcodeproj -scheme FlashScratch -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:FlashScratchTests/ScratchpadStoreTests`
  Expected: `** TEST SUCCEEDED **` with all 4 tests passing.

- [ ] **Step 5: Commit**

```bash
git add FlashScratch.swiftpm/Sources/Store/ScratchpadStore.swift FlashScratchTests/ScratchpadStoreTests.swift
git commit -m "feat: implement ScratchpadStore pure in-memory session lifecycle"
```

---

### Task 6: `InfiniteScratchpadRepresentable` (PencilKit + Synced Sticker Stage + GoodNotes Ergonomics)

**Files:**
- Create: `FlashScratch.swiftpm/Sources/Canvas/InfiniteScratchpadRepresentable.swift`

**Interfaces:**
- Consumes: `ScratchpadStore` (Task 5), `InfiniteCanvasMath` (Task 2), `StickerImageItem` (Task 2)
- Produces:
  - `struct InfiniteScratchpadRepresentable: UIViewRepresentable`: `@Bindable var store: ScratchpadStore`, `@Binding var visibleWorldRect: CGRect`, `@Binding var isToolPickerVisible: Bool`

- [ ] **Step 1: Implement `ScratchpadContainerView` and `StickerStageView` inside `FlashScratch.swiftpm/Sources/Canvas/InfiniteScratchpadRepresentable.swift`**
  - Host a root `UIView` (`ScratchpadContainerView`) containing three stacked subviews:
    1. `stickerStageView` (`UIView`, `clipsToBounds = false`, `layer.anchorPoint = .zero`, `layer.position = .zero`, `isUserInteractionEnabled = false`): displays each `StickerImageItem` `UIImageView` at `item.worldFrame` inside unscaled world coordinates, synced at 120Hz via `transform = CGAffineTransform(translationX: -contentOffset.x, y: -contentOffset.y).scaledBy(x: zoomScale, y: zoomScale)`.
    2. `canvasView` (`PKCanvasView`, `backgroundColor = .clear`, `isOpaque = false`, `minimumZoomScale = InfiniteCanvasMath.minZoomScale`, `maximumZoomScale = InfiniteCanvasMath.maxZoomScale`, `contentSize = InfiniteCanvasMath.initialCanvasSize`, `allowsUndo = false` so `WorldUndoCoordinator` owns undo exclusively without desync).
    3. `selectionOverlayView` (`StickerSelectionOverlayView`, transparent except around `selectedStickerID`): active only when `store.selectedStickerID != nil`, rendering corner resize handles, single-finger drag move, `[ ✓ 完成 ]`, and `[ 🗑️ 删此图 ]`.

- [ ] **Step 2: Wire PencilKit ergonomics, GoodNotes auto-commit, and 4-directional infinite expansion in `Coordinator`**
  - Configure `PKToolPicker` attached to `canvasView` and `UIPencilInteraction` (respecting `UIPencilPreferredAction`).
  - Detect Apple Pencil touches via a passive `UITouch.TouchType.pencil` recognizer or `PKCanvasViewDelegate` (`canvasViewDidBeginUsingTool`) -> on Pencil input, automatically commit any active sticker selection (`store.commitStickerSelection()`) and call `store.registerPencilStrokeIfNeeded()` so `canvasView.drawingPolicy` becomes `.pencilOnly` (Pencil writes, 1 finger pans, 2 fingers zoom).
  - Add a `UILongPressGestureRecognizer` on `canvasView` (with finger touch allowed) to hit-test `store.stickers` in world coordinates and select an existing sticker for repositioning/deletion; tapping outside commits selection.
  - On `scrollViewDidScroll` and `scrollViewDidZoom`: sync `stickerStageView` transform + `selectionOverlayView` screen frame (`InfiniteCanvasMath.worldToScreen`), update `visibleWorldRect`, and check `InfiniteCanvasMath.expandIfNeeded` (when not actively dragging/pinching or cleanly adjusted via `isAdjustingBounds` re-entrancy guard): apply `originDelta` to `store`, `canvasView.drawing = canvasView.drawing.transformed(...)`, `canvasView.contentSize`, and `canvasView.contentOffset`.
  - On `store.resetGeneration` change: reset `canvasView.contentSize = InfiniteCanvasMath.initialCanvasSize`, `zoomScale = 1.0`, `contentOffset = InfiniteCanvasMath.initialCenteredContentOffset(...)`, and `canvasView.drawing = store.drawing`.

- [ ] **Step 3: Build `FlashScratch` scheme to verify UIKit/PencilKit compilation cleanly**
  Run: `xcodebuild build -project FlashScratch.xcodeproj -scheme FlashScratch -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)'`
  Expected: `** BUILD SUCCEEDED **` with zero Swift 6 concurrency warnings/errors.

- [ ] **Step 4: Commit**

```bash
git add FlashScratch.swiftpm/Sources/Canvas/InfiniteScratchpadRepresentable.swift
git commit -m "feat: implement InfiniteScratchpadRepresentable with synced stickers and GoodNotes pencil ergonomics"
```

---

### Task 7: SwiftUI Views (`TopControlBarView`, `ShortcutSetupSheetView`, `MainScratchpadView`) & App Wiring

**Files:**
- Create: `FlashScratch.swiftpm/Sources/Views/TopControlBarView.swift`
- Create: `FlashScratch.swiftpm/Sources/Views/ShortcutSetupSheetView.swift`
- Create: `FlashScratch.swiftpm/Sources/Views/MainScratchpadView.swift`
- Modify: `FlashScratch.swiftpm/Sources/App/FlashScratchApp.swift`

**Interfaces:**
- Consumes: `ScratchpadStore` (Task 5), `InfiniteScratchpadRepresentable` (Task 6), `CaptureStorage` (Task 4)
- Produces: Complete user-facing UI matching spec Sections 5.2 and 5.3.

- [ ] **Step 1: Implement `FlashScratch.swiftpm/Sources/Views/TopControlBarView.swift`**
  - Translucent `.ultraThinMaterial` floating capsule adapting to `horizontalSizeClass` and narrow Slide Over (`~320pt`) via compact labels/overflow menu when width is tight:
    - Left: `⚡ 捷径设置`, `📋 贴图` (`Menu` with `粘贴剪贴板图片` and `从相册临时选图`), `✏️/🖐️` (toggles `store.pencilOnlyMode` with tooltip/label `仅笔` vs `触控+笔`), and optional tool-picker visibility toggle.
    - Right: `↩` (`store.undo()`, disabled when `!store.canUndo`), `↪` (`store.redo()`, disabled when `!store.canRedo`), and prominent red capsule **`🗑️ 销毁`** (`store.clearAll()`, disabled when `!store.canClear`, zero confirmation alert).

- [ ] **Step 2: Implement `FlashScratch.swiftpm/Sources/Views/ShortcutSetupSheetView.swift`**
  - Include clear 2-step illustrated setup instructions (1: Shortcuts `截取屏幕` → `在 FlashScratch 中打开截图`, suggesting turning off "Show Preview"; 2: bind to AssistiveTouch `轻点一下`, Apple Pencil Pro `轻捏`, or Control Center), Slide Over tip, honest DRM black-screen note, and `[ 打开「快捷指令」App ]` button opening `URL(string: "shortcuts://")!`. Do NOT include `.shortcut` download links or iCloud shortcut URLs.

- [ ] **Step 3: Implement `FlashScratch.swiftpm/Sources/Views/MainScratchpadView.swift` & wire `FlashScratch.swiftpm/Sources/App/FlashScratchApp.swift`**
  - In `MainScratchpadView`: track container size via `GeometryReader` updating `store.latestViewportSize`, compose `InfiniteScratchpadRepresentable`, `TopControlBarView`, `PhotosPicker` (reads `Data` via `loadTransferable(type: Data.self)`, validates via `CaptureStorage.decodeAndDownsample`, calls `store.insertSticker`, or sets toast on invalid image without touching existing canvas), clipboard paste (`UIPasteboard.general.image` / data with invalid-image toast fallback), auto-dismissing `1.5s` toast pill, and `.sheet(isPresented: $showSetupSheet)`.
  - In `FlashScratchApp`: hold `@State private var store = ScratchpadStore()`, call `store.consumePendingCaptureIfAvailable()` on `.active` `scenePhase` and on `.flashScratchPendingCaptureDidArrive` notification.

- [ ] **Step 4: Build and run full test suite on macOS**
  Run: `xcodebuild test -project FlashScratch.xcodeproj -scheme FlashScratch -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)'`
  Expected: `** TEST SUCCEEDED **` with all unit tests passing and clean app build.

- [ ] **Step 5: Commit**

```bash
git add FlashScratch.swiftpm/Sources/Views/TopControlBarView.swift FlashScratch.swiftpm/Sources/Views/ShortcutSetupSheetView.swift FlashScratch.swiftpm/Sources/Views/MainScratchpadView.swift FlashScratch.swiftpm/Sources/App/FlashScratchApp.swift
git commit -m "feat: add adaptive TopControlBar, ShortcutSetupSheet, and MainScratchpadView"
```

---

### Task 8: App Store Review Notes, iPad Swift Playgrounds Transfer Guide, & Verification Checklist

**Files:**
- Create: `docs/superpowers/plans/REVIEW_NOTES.md`
- Create: `README.md`

**Interfaces:**
- Consumes: Final built app behavior from Tasks 1–7
- Produces: Copy-pasteable App Store Connect Review Notes, clear Chinese README guiding the user how to drop `FlashScratch.swiftpm` into iPad Swift Playgrounds and how to run GitHub Actions cloud Mac build/tests, and manual physical iPad QA verification checklist.

- [ ] **Step 1: Write `docs/superpowers/plans/REVIEW_NOTES.md` and `README.md`**
  - In `REVIEW_NOTES.md`: Document standalone Reviewer test path (launch directly -> draw with finger immediately -> paste/pick temporary image -> move/resize sticker -> tap `🗑️ 销毁` -> zero Photo Library writes), Shortcuts AppIntent test path (`Take Screenshot` -> `Open Screenshot in FlashScratch`), and explicitly state why no `NSPhotoLibraryAddUsageDescription` or background modes are needed.
  - In `README.md`: Step-by-step Chinese guide for (1) running `FlashScratch.swiftpm` directly on iPad via Swift Playgrounds without a Mac, (2) validating & archiving with GitHub Actions `macos-latest` when `AppIntents` / App Store distribution is needed.

- [ ] **Step 2: Run full macOS unit test suite & `Info.plist` / build verification**
  Run: `xcodebuild test -project FlashScratch.xcodeproj -scheme FlashScratch -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)'`
  Expected: `** TEST SUCCEEDED **`, 0 warnings on strict concurrency, zero `NSPhotoLibraryAddUsageDescription` or background capture keys in built `Info.plist`.

- [ ] **Step 3: Execute physical iPad verification checklist (on target iPad hardware before App Store submission)**
  - Verify Apple Pencil Pro / 2nd-gen double-tap eraser toggle, auto-switch to GoodNotes-style 1-finger pan + Pencil draw, 4-directional expansion past top/left edges + Undo alignment, Slide Over `320pt` toolbar layout, and Shortcuts capture from Bilibili / WeChat Rain Classroom -> `🗑️ 销毁`.

- [ ] **Step 4: Commit**

```bash
git add docs/superpowers/plans/REVIEW_NOTES.md README.md
git commit -m "docs: add App Store review notes, iPad Swift Playgrounds guide, and QA checklist"
```
