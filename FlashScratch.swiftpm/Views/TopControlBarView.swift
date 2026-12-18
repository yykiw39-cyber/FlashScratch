import SwiftUI

/// External study apps that FlashScratch can jump back to immediately after destroying a session.
enum ReturnTargetApp: String, CaseIterable, Identifiable, Sendable {
    case bilibili
    case chatgpt

    var id: String { rawValue }

    var compactTitle: String {
        switch self {
        case .bilibili:
            return "B站"
        case .chatgpt:
            return "GPT"
        }
    }

    var wideTitle: String {
        switch self {
        case .bilibili:
            return "毁→B站"
        case .chatgpt:
            return "毁→GPT"
        }
    }

    var accessibilityTitle: String {
        switch self {
        case .bilibili:
            return "销毁并返回 B站"
        case .chatgpt:
            return "销毁并返回 ChatGPT"
        }
    }

    var helpText: String {
        switch self {
        case .bilibili:
            return "立即清空所有笔迹与截图并返回哔哩哔哩"
        case .chatgpt:
            return "立即清空所有笔迹与截图并返回 ChatGPT"
        }
    }

    var candidateURLs: [URL] {
        switch self {
        case .bilibili:
            return [
                URL(string: "bilibili://")!,
                URL(string: "bilibilihd://")!
            ]
        case .chatgpt:
            return [
                URL(string: "chatgpt://")!,
                URL(string: "openai://")!,
                URL(string: "com.openai.chat://")!
            ]
        }
    }

    var missingAppToast: String {
        switch self {
        case .bilibili:
            return "已销毁，但未检测到哔哩哔哩 App"
        case .chatgpt:
            return "已销毁，但未检测到 ChatGPT App"
        }
    }

    var tintColor: Color {
        switch self {
        case .bilibili:
            return .pink
        case .chatgpt:
            return .teal
        }
    }
}

/// Translucent floating control capsule adapting across full-screen, Split View, and 320pt Slide Over.
struct TopControlBarView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @Bindable var store: ScratchpadStore
    @Binding var isToolPickerVisible: Bool

    let availableWidth: CGFloat
    let onShowSetup: () -> Void
    let onPasteFromClipboard: () -> Void
    let onPickFromPhotos: () -> Void
    let onClearAndReturn: (ReturnTargetApp) -> Void

    init(
        store: ScratchpadStore,
        isToolPickerVisible: Binding<Bool>,
        availableWidth: CGFloat,
        onShowSetup: @escaping () -> Void,
        onPasteFromClipboard: @escaping () -> Void,
        onPickFromPhotos: @escaping () -> Void,
        onClearAndReturn: @escaping (ReturnTargetApp) -> Void = { _ in }
    ) {
        self._store = Bindable(wrappedValue: store)
        self._isToolPickerVisible = isToolPickerVisible
        self.availableWidth = availableWidth
        self.onShowSetup = onShowSetup
        self.onPasteFromClipboard = onPasteFromClipboard
        self.onPickFromPhotos = onPickFromPhotos
        self.onClearAndReturn = onClearAndReturn
    }

    private var allowsWideBar: Bool {
        availableWidth >= 520
    }

    private var usesTightOuterPadding: Bool {
        availableWidth < 520 || horizontalSizeClass == .compact
    }

    var body: some View {
        Group {
            if allowsWideBar {
                ViewThatFits(in: .horizontal) {
                    wideBar
                    compactBar
                    overflowCompactBar
                    ultraCompactBar
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    compactBar
                    overflowCompactBar
                    ultraCompactBar
                }
            }
        }
        .padding(.horizontal, usesTightOuterPadding ? 8 : 12)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
        )
        .environment(\.colorScheme, .light)
        .shadow(color: .black.opacity(0.10), radius: 10, x: 0, y: 4)
        .frame(maxWidth: 980)
    }

    private var wideBar: some View {
        HStack(spacing: 8) {
            setupButton(compact: false)
            insertStickerMenu(compact: false)
            paperStyleMenu(compact: false)
            pencilModeToggleButton(compact: false)
            toolPickerToggleButton(compact: false)

            Spacer(minLength: 12)

            undoButton(compact: false)
            redoButton(compact: false)
            clearButton(compact: false)
            returnButton(for: .bilibili, compact: false)
            returnButton(for: .chatgpt, compact: false)
        }
    }

    private var compactBar: some View {
        HStack(spacing: 3) {
            setupButton(compact: true)
            insertStickerMenu(compact: true)
            paperStyleMenu(compact: true)
            pencilModeToggleButton(compact: true)
            toolPickerToggleButton(compact: true)

            Divider()
                .frame(height: 16)

            undoButton(compact: true)
            redoButton(compact: true)
            clearButton(compact: true)
            returnButton(for: .bilibili, compact: true)
            returnButton(for: .chatgpt, compact: true)
        }
    }

    private var overflowCompactBar: some View {
        HStack(spacing: 3) {
            overflowToolsMenu
            insertStickerMenu(compact: true)
            pencilModeToggleButton(compact: true)
            undoButton(compact: true)
            redoButton(compact: true)
            clearButton(compact: true)
            returnButton(for: .bilibili, compact: true)
            returnButton(for: .chatgpt, compact: true)
        }
    }

    private var ultraCompactBar: some View {
        HStack(spacing: 3) {
            overflowToolsMenu
            insertStickerMenu(compact: true)
            pencilModeToggleButton(compact: true)
            undoButton(compact: true)
            redoButton(compact: true)
            clearButton(compact: true, iconOnly: true)
            returnButton(for: .bilibili, compact: true)
            returnButton(for: .chatgpt, compact: true)
        }
    }

    @ViewBuilder
    private var paperStyleMenuItems: some View {
        ForEach(CanvasPaperStyle.allCases) { style in
            Button {
                store.paperStyle = style
            } label: {
                Label(
                    style.title,
                    systemImage: store.paperStyle == style ? "checkmark" : style.systemImageName
                )
            }
        }
    }

    private var overflowToolsMenu: some View {
        Menu {
            Menu {
                paperStyleMenuItems
            } label: {
                Label("画布背景：\(store.paperStyle.title)", systemImage: store.paperStyle.systemImageName)
            }
            Button(action: onShowSetup) {
                Label("⚡ 捷径设置", systemImage: "bolt.fill")
            }
            Button {
                isToolPickerVisible.toggle()
            } label: {
                Label(
                    isToolPickerVisible ? "隐藏画笔工具栏" : "显示画笔工具栏",
                    systemImage: toolPickerSymbolName
                )
            }
        } label: {
            compactIconCapsule {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 14, weight: .semibold))
            }
        }
        .accessibilityLabel("更多选项")
        .help("画布背景、捷径设置与工具栏开关")
    }

    private func paperStyleMenu(compact: Bool) -> some View {
        let isPatternActive = store.paperStyle != .blank
        return Menu {
            paperStyleMenuItems
        } label: {
            if compact {
                compactIconCapsule(isHighlighted: isPatternActive) {
                    Image(systemName: store.paperStyle.systemImageName)
                        .font(.system(size: 13.5, weight: .semibold))
                }
            } else {
                widePillCapsule(isHighlighted: isPatternActive) {
                    HStack(spacing: 4) {
                        Image(systemName: store.paperStyle.systemImageName)
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(store.paperStyle.title)
                            .font(.subheadline.weight(.medium))
                    }
                }
            }
        }
        .accessibilityLabel("画布背景：\(store.paperStyle.title)")
        .help("切换纯白、点阵、方格或横线背景")
    }

    private func setupButton(compact: Bool) -> some View {
        Button(action: onShowSetup) {
            if compact {
                compactIconCapsule {
                    Text("⚡")
                        .font(.system(size: 14))
                }
            } else {
                widePillCapsule {
                    Text("⚡ 捷径设置")
                        .font(.subheadline.weight(.medium))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("捷径设置")
        .help("查看 30 秒一键截屏快捷指令设置")
    }

    private func insertStickerMenu(compact: Bool) -> some View {
        Menu {
            Button(action: onPasteFromClipboard) {
                Label("粘贴剪贴板图片", systemImage: "doc.on.clipboard")
            }
            Button(action: onPickFromPhotos) {
                Label("从相册临时选图", systemImage: "photo.on.rectangle")
            }
        } label: {
            if compact {
                compactIconCapsule {
                    Text("📋")
                        .font(.system(size: 14))
                }
            } else {
                widePillCapsule {
                    Text("📋 贴图")
                        .font(.subheadline.weight(.medium))
                }
            }
        }
        .accessibilityLabel("贴图")
        .help("粘贴剪贴板图片或从相册临时选图")
    }

    private func pencilModeToggleButton(compact: Bool) -> some View {
        let icon = store.pencilOnlyMode ? "✏️" : "🖐️"
        let title = store.pencilOnlyMode ? "仅笔" : "触控+笔"
        let accessibilityText = store.pencilOnlyMode
            ? "仅 Apple Pencil 书写，点击切换为触控加笔"
            : "触控与 Apple Pencil 均可书写，点击切换为仅笔"

        return Button {
            store.togglePencilOnlyMode()
        } label: {
            if compact {
                compactIconCapsule(isHighlighted: store.pencilOnlyMode) {
                    Text(icon)
                        .font(.system(size: 14))
                }
            } else {
                widePillCapsule(isHighlighted: store.pencilOnlyMode) {
                    Text("\(icon) \(title)")
                        .font(.subheadline.weight(.medium))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText)
        .help(accessibilityText)
    }

    private func toolPickerToggleButton(compact: Bool) -> some View {
        let helpText = isToolPickerVisible ? "隐藏画笔工具栏" : "显示画笔工具栏"

        return Button {
            isToolPickerVisible.toggle()
        } label: {
            if compact {
                compactIconCapsule(isHighlighted: isToolPickerVisible) {
                    Image(systemName: toolPickerSymbolName)
                        .font(.system(size: 14, weight: .semibold))
                }
            } else {
                widePillCapsule(isHighlighted: isToolPickerVisible) {
                    HStack(spacing: 4) {
                        Image(systemName: toolPickerSymbolName)
                            .font(.system(size: 14, weight: .semibold))
                        Text("工具栏")
                            .font(.subheadline.weight(.medium))
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(helpText)
        .help(helpText)
    }

    private func undoButton(compact: Bool) -> some View {
        Button {
            store.undo()
        } label: {
            historyIconLabel(systemName: "arrow.uturn.backward", isEnabled: store.canUndo, compact: compact)
        }
        .buttonStyle(.plain)
        .disabled(!store.canUndo)
        .keyboardShortcut("z", modifiers: .command)
        .accessibilityLabel("撤销")
        .help("撤销")
    }

    private func redoButton(compact: Bool) -> some View {
        Button {
            store.redo()
        } label: {
            historyIconLabel(systemName: "arrow.uturn.forward", isEnabled: store.canRedo, compact: compact)
        }
        .buttonStyle(.plain)
        .disabled(!store.canRedo)
        .keyboardShortcut("z", modifiers: [.command, .shift])
        .accessibilityLabel("重做")
        .help("重做")
    }

    private func clearButton(compact: Bool, iconOnly: Bool = false) -> some View {
        Button {
            store.clearAll()
        } label: {
            Text(iconOnly ? "🗑️" : "🗑️ 销毁")
                .font(.system(size: compact ? 13 : 14, weight: .semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(store.canClear ? Color.white : Color.red.opacity(0.42))
                .padding(.horizontal, iconOnly ? 7 : (compact ? 8 : 12))
                .padding(.vertical, 6)
                .frame(minHeight: 30)
                .background(
                    Capsule()
                        .fill(store.canClear ? Color.red : Color.red.opacity(0.12))
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!store.canClear)
        .accessibilityLabel("销毁当前草稿")
        .help("立即清空所有笔迹与临时图片（无需确认）")
    }

    private func returnButton(for target: ReturnTargetApp, compact: Bool) -> some View {
        Button {
            onClearAndReturn(target)
        } label: {
            HStack(spacing: 3) {
                if !compact {
                    Image(systemName: "arrow.uturn.left")
                        .font(.system(size: 11, weight: .bold))
                }
                Text(compact ? target.compactTitle : target.wideTitle)
                    .font(.system(size: compact ? 12.5 : 13.5, weight: .semibold))
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(target.tintColor)
            .padding(.horizontal, compact ? 7 : 10)
            .padding(.vertical, 6)
            .frame(minHeight: 30)
            .background(
                Capsule()
                    .fill(target.tintColor.opacity(0.14))
            )
            .overlay(
                Capsule()
                    .strokeBorder(target.tintColor.opacity(0.32), lineWidth: 0.75)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(target.accessibilityTitle)
        .help(target.helpText)
    }

    private var toolPickerSymbolName: String {
        isToolPickerVisible ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle"
    }

    private func widePillCapsule<Content: View>(
        isHighlighted: Bool = false,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(isHighlighted ? Color.accentColor : Color.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(isHighlighted ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06))
            )
            .contentShape(Capsule())
    }

    private func compactIconCapsule<Content: View>(
        isHighlighted: Bool = false,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .foregroundStyle(isHighlighted ? Color.accentColor : Color.primary)
            .frame(minWidth: 26, minHeight: 30)
            .padding(.horizontal, 2)
            .background(
                Capsule()
                    .fill(isHighlighted ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06))
            )
            .contentShape(Capsule())
    }

    private func historyIconLabel(systemName: String, isEnabled: Bool, compact: Bool) -> some View {
        Image(systemName: systemName)
            .font(.system(size: compact ? 13 : 14, weight: .semibold))
            .foregroundStyle(isEnabled ? Color.primary : Color.secondary.opacity(0.42))
            .frame(minWidth: compact ? 26 : 32, minHeight: 30)
            .padding(.horizontal, compact ? 2 : 4)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(isEnabled ? 0.06 : 0.03))
            )
            .contentShape(Capsule())
    }
}
