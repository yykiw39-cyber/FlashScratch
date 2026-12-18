import SwiftUI
import UIKit

/// Guided 2-step onboarding sheet explaining native Shortcuts setup, trigger bindings, Slide Over tips, and DRM limits.
struct ShortcutSetupSheetView: View {
    private static let shortcutsURL = URL(string: "shortcuts://")!

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    init() {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headerBanner
                    stepOneCard
                    stepTwoCard
                    slideOverTipCard
                    drmLimitationCard
                }
                .padding(20)
                .frame(maxWidth: 680, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("一键截屏设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private var headerBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("30 秒配好跨 App 瞬时演算", systemImage: "bolt.fill")
                .font(.title3.bold())
                .foregroundStyle(.primary)

            Text("在 B站、雨课堂或任意界面看课时，一键抓取屏幕直接进入四向无限草稿纸；不写入系统相册，算完点「🗑️ 销毁」即可。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var stepOneCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            stepHeader(number: "1", title: "在「快捷指令」新建 2 步指令")

            VStack(spacing: 8) {
                shortcutActionPill(
                    icon: "camera.viewfinder",
                    title: "截取屏幕",
                    subtitle: "英文系统搜索 Take Screenshot"
                )

                Image(systemName: "arrow.down")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)

                shortcutActionPill(
                    icon: "square.and.pencil",
                    title: "Open Screenshot in FlashScratch",
                    subtitle: "中文系统若未显示中文标题，搜索「FlashScratch」或「Open Screenshot in FlashScratch」即可找到，参数保持默认「屏幕截图」"
                )
            }

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "lightbulb.fill")
                    .foregroundStyle(.orange)
                    .padding(.top, 2)
                Text("强烈建议点开第 1 步「截取屏幕」右侧的展开箭头，关闭「显示预览（Show Preview）」——截屏后不弹系统编辑框、不入相册，直接秒进 FlashScratch。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            Button {
                openURL(Self.shortcutsURL)
            } label: {
                Label("打开「快捷指令」App", systemImage: "arrow.up.forward.app.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var stepTwoCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            stepHeader(number: "2", title: "绑定最顺手的触发方式（三选一）")

            triggerGuideRow(
                icon: "hand.tap",
                title: "辅助触控（小白点轻点一下）",
                detail: "打开「设置 → 辅助功能 → 触控 → 辅助触控 → 自定操作 → 轻点一下」，选择刚建好的快捷指令。"
            )

            Divider()

            triggerGuideRow(
                icon: "pencil.tip",
                title: "Apple Pencil Pro 轻捏",
                detail: "打开「设置 → Apple Pencil → 轻捏 → 快捷指令」，绑定该指令，看课途中握笔轻捏即可直接抓题推导。"
            )

            Divider()

            triggerGuideRow(
                icon: "switch.2",
                title: "控制中心按钮",
                detail: "从屏幕右上角下滑打开控制中心，点左上角「+」添加「快捷指令」控件并选择该指令。"
            )
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var slideOverTipCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "rectangle.righthalf.inset.filled")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 4) {
                Text("Slide Over 侧拉浮窗技巧")
                    .font(.headline)
                Text("将 FlashScratch 拖成 Slide Over 侧拉浮窗悬停在 B站 / 雨课堂上方。截屏演算完点击顶部「🗑️ 销毁」，手指把浮窗向右一甩收起，即可无缝继续听课。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var drmLimitationCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.shield")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 4) {
                Text("关于 DRM 版权加密画面的说明")
                    .font(.subheadline.weight(.semibold))
                Text("部分严格启用了 DRM 版权保护的付费加密课程或影视内容，受 iPadOS 系统安全策略限制，系统截屏可能捕获为黑屏画面；此时可使用「📋 贴图」或直接将本应用当作纯白无限草稿纸演算。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func stepHeader(number: String, title: String) -> some View {
        HStack(spacing: 10) {
            Text(number)
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Color.accentColor, in: Circle())

            Text(title)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func shortcutActionPill(icon: String, title: String, subtitle: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func triggerGuideRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 24)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
