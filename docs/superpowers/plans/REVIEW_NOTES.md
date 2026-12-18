# App Store Connect Review Notes & QA Verification Checklist

## 1. App Store Connect Review Notes (Copy-Paste Ready)

> Copy the English section below directly into **App Store Connect → App Review Information → Notes**.

```text
App Overview:
FlashScratch is a zero-trace, pure in-memory infinite scratchpad for iPadOS designed for students and problem-solving sessions. It supports Apple Pencil and finger sketching on a 4-way expandable canvas, temporary reference image stickers, and one-tap session destruction ("🗑️ 销毁").

1. Standalone App Review Path (No Shortcuts Setup Required):
- Launch FlashScratch directly. You immediately land on a blank white infinite canvas with the PencilKit tool picker visible.
- Draw immediately with a finger or Apple Pencil.
- Note on Apple Pencil auto-switch: On the first Apple Pencil stroke of a session, the app automatically switches to Pencil-only drawing mode ("✏️ 仅笔" — 1-finger pans, 2-finger pinches/zooms, Apple Pencil writes) and displays a brief toast notification. You can toggle back to finger + Pencil drawing ("🖐️ 触控+笔") at any time via the top floating capsule bar.
- Tap "📋 贴图" (or the clipboard icon in compact/Slide Over widths) in the top bar to test temporary image stickers:
  • "粘贴剪贴板图片": Pastes an image from UIPasteboard.
  • "从相册临时选图": Opens the system out-of-process PhotosPicker to select an image without granting full Photo Library permissions.
- Drag the inserted sticker to reposition it and drag its corner handles to resize, then tap the floating "✓ 完成" button (or tap outside the sticker / begin writing with Apple Pencil) to lock it onto the canvas, or tap "🗑️ 删此图" on the sticker overlay to remove it (long-press any locked sticker to re-select, adjust, or delete it).
- Tap the red "🗑️ 销毁" button at the right end of the top bar: all ink strokes, stickers, undo/redo history, and any temporary capture file are wiped immediately without confirmation and with zero writes to the Photo Library.

2. Shortcuts (AppIntents) Review Path:
- FlashScratch provides two AppIntents in Shortcuts:
  • "Open Screenshot in FlashScratch" (OpenScreenshotScratchpadIntent, accepts an image parameter)
  • "Open FlashScratch" (OpenBlankScratchpadIntent, launches a blank scratchpad)
- To test the screenshot workflow:
  1. Open Apple's built-in Shortcuts app and create a 2-step shortcut:
     - Step 1: "Take Screenshot" (recommended: expand the action and turn off "Show Preview" so no preview/Photos write occurs).
     - Step 2: "Open Screenshot in FlashScratch" with the screenshot output passed as its input parameter.
  2. Run the shortcut from any screen. FlashScratch opens immediately with the screenshot placed in the center of the infinite canvas for annotation.
  3. Tap "🗑️ 销毁" when finished to erase the screenshot and all strokes immediately.
- Note: An in-app guide for this 2-step Shortcuts setup is also available by tapping "⚡ 捷径设置" in the top bar.

3. Privacy, Permissions & Zero-Trace Architecture Justification:
- No NSPhotoLibraryAddUsageDescription or Photo Library write access: FlashScratch never saves screenshots, drawings, or exported images to the user's Photo Library. "从相册临时选图" uses SwiftUI's system out-of-process PhotosPicker, which requires no Photo Library authorization.
- No UIBackgroundModes / No Background Screen Capture: FlashScratch does not use ReplayKit, background screen-capture, audio, or VoIP background modes. All screenshot handoff is strictly user-initiated through iPadOS Shortcuts ("Take Screenshot" -> "Open Screenshot in FlashScratch").
- Ephemeral Temporary File Handling: Incoming Shortcuts image bytes are staged solely to FileManager.default.temporaryDirectory/pending_capture.tmp, immediately deleted upon first read into memory, and also purged when tapping "🗑️ 销毁".
- Privacy Manifest (PrivacyInfo.xcprivacy): NSPrivacyTracking is false, with zero tracking domains, zero collected data types, and zero required-reason accessed API categories declared.
- Multitasking Support: UIRequiresFullScreen is false and UIApplicationSupportsMultipleScenes is true to support Split View and 320pt Slide Over alongside video/lecture apps.
```

---

## 2. 中文提审备注参考（供开发者对照）

- **独立审核路径（无需配置快捷指令）**：
  1. 直接启动 App 进入纯白无限草稿纸，可用手指或 Apple Pencil 直接书写；
  2. 首次检测到 Apple Pencil 书写时，单次会话自动切换为「✏️ 仅笔」模式（单指拖动、双指缩放、Pencil 书写），可随时在顶部胶囊栏切回「🖐️ 触控+笔」；
  3. 点击顶部「📋 贴图」（窄屏为 `📋` 图标），可选择「粘贴剪贴板图片」或通过系统 `PhotosPicker`「从相册临时选图」；
  4. 单指拖动贴图位置、拖拽四角控制点调整大小，点击悬浮胶囊「✓ 完成」（或点击空白处 / 用 Apple Pencil 直接书写）锁定贴图，或点击「🗑️ 删此图」删除该贴图（长按已锁定贴图可重新选中调整或删除）；
  5. 点击顶部红色「🗑️ 销毁」，立即清空所有笔迹、贴图、撤销栈与临时缓存，且不向系统相册写入任何内容。
- **快捷指令（AppIntents）审核路径**：
  1. 在系统「快捷指令」App 中创建两步指令：`截取屏幕`（`Take Screenshot`，建议关闭「显示预览」）→ 搜索 `FlashScratch` 或 `Open Screenshot in FlashScratch` 添加 `Open Screenshot in FlashScratch`（当前未附带 `.lproj` / `.xcstrings` 中文本地化资源，中文 iPadOS 下仍会在 `FlashScratch` 分组中显示英文标题）；
  2. 运行快捷指令后自动拉起 FlashScratch 并载入截图，批注后点「🗑️ 销毁」即焚；
  3. App 内点击「⚡ 捷径设置」即可查看图文引导。
- **权限与隐私说明**：
  - 未申请 `NSPhotoLibraryAddUsageDescription`（不写相册）；
  - 未启用任何 `UIBackgroundModes`（无后台录屏/截屏）；
  - 截屏数据仅经系统 `IntentFile` 暂存于沙盒 `tmp/pending_capture.tmp`，读取入内存后立即删除，`🗑️ 销毁` 时同步清理。

---

## 3. macOS / GitHub Actions CI Verification Checklist (Pending Execution)

> **Status Note:** This checklist has **not** been executed on the Windows development host because `swift` and `xcodebuild` require macOS. Run these checks via `.github/workflows/ios-ci.yml` (`macos-latest`) or on a Mac before release.

- [ ] **XcodeGen Project Generation:** `xcodegen generate` succeeds from `project.yml` with `SWIFT_VERSION: "6.0"` and iOS `18.0` deployment target.
- [ ] **Property List Validation:**
  - [ ] `plutil -lint FlashScratch/Info.plist` passes.
  - [ ] `plutil -lint FlashScratch/PrivacyInfo.xcprivacy` passes.
  - [ ] `plutil -lint FlashScratch.swiftpm/CustomInfo.plist` passes.
- [ ] **Unit Test Execution on iPad Simulator:**
  Run:
  ```bash
  xcodebuild test \
    -project FlashScratch.xcodeproj \
    -scheme FlashScratch \
    -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' \
    CODE_SIGNING_ALLOWED=NO
  ```
  Verify `** TEST SUCCEEDED **` with 0 strict-concurrency warnings across all 5 test suites in `FlashScratchTests/`:
  - [ ] `CaptureStorageTests` (6 tests: single-read deletion, corrupted data rejection, 4096px downsample cap, missing-file nil, idempotent purge, AppIntent static contract)
  - [ ] `InfiniteCanvasMathTests` (10 tests: 4-way expansion math, origin delta, centered sticker framing, `60pt` minimum clamp, edge threshold / zero-zoom / non-finite guards, world/screen round-trip)
  - [ ] `ScratchpadStoreTests` (11 tests: sticker insertion, incoming capture overwrite & undo reset, `clearAll` mid-edit, frame clamping, Pencil auto-switch toast, single-consume capture, origin shift undo preservation, selection/delete lifecycle, capture dir purge, invalid image guard, toast revision increment)
  - [ ] `WorldUndoCoordinatorTests` (6 tests: origin-shifted undo/redo translation, reset, repeated shifts, duplicate commit guard, max history pruning, empty boundaries)
  - [ ] `SmokeTests` (2 tests: `NSPhotoLibraryAddUsageDescription` omitted, `UIBackgroundModes` excludes `screen-capture`/`audio`/`voip`, `UIRequiresFullScreen == false`)
- [ ] **Built `Info.plist` Inspection:** Confirm final built app bundle contains zero `NSPhotoLibraryAddUsageDescription`, zero `UIBackgroundModes` screen-capture keys, and `UIRequiresFullScreen = false`.

---

## 4. Physical iPad Hardware QA Checklist (Pending Execution on Target iPad)

> Execute on physical iPad hardware (e.g., iPadOS 18+ with Apple Pencil 2nd-gen or Apple Pencil Pro) prior to TestFlight / App Store submission.

- [ ] **Direct Launch & Pencil Ergonomics:**
  - [ ] App launches directly into a clean white canvas with `PKToolPicker` visible and accepts finger + Apple Pencil strokes immediately (`🖐️ 触控+笔`).
  - [ ] First Apple Pencil stroke triggers GoodNotes-style auto-switch to `✏️ 仅笔` mode (1-finger pan, 2-finger pinch zoom, Pencil write) and shows toast `"已开启仅 Apple Pencil 书写（单指拖动，双指缩放）"` once per session.
  - [ ] Tapping `✏️ 仅笔` / `🖐️ 触控+笔` in `TopControlBarView` toggles finger drawing on/off reliably.
  - [ ] Apple Pencil Pro / 2nd-gen double-tap (`UIPencilInteraction`) switches between pen and eraser both when `PKToolPicker` is visible and when hidden.
- [ ] **4-Directional Infinite Canvas & Undo Alignment:**
  - [ ] Dragging past all 4 edges (top, left, right, bottom) smoothly expands the canvas without jumping the viewport.
  - [ ] Drawing before and after top/left edge expansions and then tapping Undo / Redo (`⌘Z` / `⇧⌘Z` or toolbar buttons) keeps all strokes and stickers aligned in world coordinates.
- [ ] **Stickers & `🗑️ 销毁` Zero-Trace Flow:**
  - [ ] `📋 贴图 → 粘贴剪贴板图片` inserts clipboard image at visible viewport center.
  - [ ] `📋 贴图 → 从相册临时选图` opens `PhotosPicker` without any Photo Library permission prompt.
  - [ ] Sticker drag, corner resize (`>= 60pt`), tap-outside lock, long-press re-select, and delete all work smoothly.
  - [ ] Tapping `🗑️ 销毁` clears strokes, stickers, and undo/redo immediately with zero confirmation alert and zero new files/photos in Photos app.
- [ ] **Adaptive Multitasking Layout (`TopControlBarView`):**
  - [ ] Full Screen & wide Split View (>= 520pt): full pill labels (`⚡ 捷径设置`, `📋 贴图`, `✏️ 仅笔`/`🖐️ 触控+笔`, `工具栏`, Undo/Redo, `🗑️ 销毁`).
  - [ ] Narrow Split View & `320pt` Slide Over: gracefully switches to compact icon capsules / `...` overflow menu with `🗑️ 销毁` always visible and tappable.
- [ ] **Shortcuts Capture from Bilibili & WeChat Rain Classroom:**
  - [ ] Running `截取屏幕`（关闭显示预览）→ `Open Screenshot in FlashScratch` via AssistiveTouch (小白点), Apple Pencil Pro Squeeze (轻捏), or Control Center opens FlashScratch in Slide Over / full screen with the screenshot centered.
  - [ ] Verify Photos app contains **0** newly saved screenshots after capturing, annotating, and tapping `🗑️ 销毁`.
  - [ ] Verify DRM-protected playback behavior matches `ShortcutSetupSheetView` guidance (no crash if OS returns a black frame; `📋 贴图` and blank scratchpad remain usable).
