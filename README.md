# FlashScratch（瞬时演算纸）

专为 iPadOS 设计的**零痕迹、四向无限纯白演算草稿纸**。看网课（B站、雨课堂等）需要临时算题推导时，一键截屏直接进入草稿纸批注演算；算完点击 **`🗑️ 销毁`** 立即清空，不往系统相册存留任何废图。

> **适合人群**：在 **Windows 电脑 + iPad（无 Mac）** 环境下开发或自用测试的用户，以及需要通过 GitHub Actions 云端 macOS 自动测试与打包上架的开发者。

---

## 核心特性

- **四向无限纯白画布**：初始 `4000×4000 pt` 纯白画布，靠近上、下、左、右边缘 `600 pt` 时自动各扩展 `1200 pt`，支持 `0.2x–5.0x` 缩放；向左上扩展后撤销/重做仍保持坐标精准对齐。
- **GoodNotes 手感自动切换**：启动后手指和 Apple Pencil 均可直接书写；一旦检测到 Apple Pencil 首笔输入，当次会话自动开启 **`✏️ 仅笔`** 模式（单指拖动、双指缩放、Pencil 书写），也可随时在顶部胶囊栏切回 **`🖐️ 触控+笔`**，并支持 Pencil 双击切换橡皮擦。
- **零痕迹快捷指令截屏**：通过 iPadOS 原生「快捷指令」(`Take Screenshot` → `Open Screenshot in FlashScratch`) 传图，仅以临时文件暂存于系统 `tmp/pending_capture.tmp`，读入内存后立即删除，**不申请相册写入权限、不启用后台录屏**。
- **临时贴图与即刻销毁**：支持 **`📋 贴图`**（粘贴剪贴板图片 / 通过无权限弹窗的 `PhotosPicker` 临时选图）、拖动缩放贴图与锁定；算完点击顶部红色 **`🗑️ 销毁`** 无需确认直接清空全部笔迹、贴图与撤销栈。
- **自适应多任务浮窗**：支持 Full Screen、Split View 与 **`320 pt` Slide Over 侧拉浮窗**，顶部控制栏自动折叠适配窄屏，确保 **`🗑️ 销毁`** 按钮始终清晰可点。

---

## 目录结构

```text
FlashScratch/
├── FlashScratch.swiftpm/              # 可直接在 iPad Swift Playgrounds 打开运行的 Swift App Playground
│   ├── Package.swift                  # iPadOS 18.0+ Swift Playgrounds App 清单 (AppModule，path: ".")
│   ├── App/FlashScratchApp.swift      # 应用入口，监听前台激活与快捷指令临时截屏通知
│   ├── Canvas/                        # 四向扩展数学、WorldUndoCoordinator、PencilKit + 贴图舞台容器
│   ├── Intents/                       # CaptureStorage（tmp 单槽读写销毁）与 AppIntents 定义
│   ├── Models/                        # StickerImageItem 模型
│   ├── Store/                         # ScratchpadStore 纯内存会话状态管理
│   ├── Views/                         # MainScratchpadView、TopControlBarView、ShortcutSetupSheetView
│   └── Assets.xcassets/               # AppIcon 与 AccentColor
├── FlashScratch/                      # XcodeGen / App Store 构建配置
│   ├── Info.plist                     # 无 NSPhotoLibraryAddUsageDescription、无后台录屏权限
│   └── PrivacyInfo.xcprivacy          # 隐私清单（无追踪、无数据收集）
├── FlashScratchTests/                 # 5 个 XCTest 单元测试套件
│   ├── CaptureStorageTests.swift
│   ├── InfiniteCanvasMathTests.swift
│   ├── ScratchpadStoreTests.swift
│   ├── SmokeTests.swift
│   └── WorldUndoCoordinatorTests.swift
├── project.yml                        # XcodeGen 项目描述文件（Swift 6.0 / iOS 18.0）
├── .github/workflows/ios-ci.yml       # GitHub Actions macos-latest 自动生成工程并运行单元测试
└── docs/superpowers/plans/REVIEW_NOTES.md  # App Store Connect 审核备注与真机 QA 检查清单
```

---

## 方式一：Windows + iPad 用免费 Swift Playgrounds 立即运行（无需 Mac）

如果你手头只有 Windows 电脑和 iPad，可以直接把 `FlashScratch.swiftpm` 传到 iPad，用 Apple 官方免费的 **Swift Playgrounds** 直接编译运行在你的 iPad 上。

### 第 1 步：把 `FlashScratch.swiftpm` 传到 iPad

在 Windows 上获取本项目代码后，找到仓库根目录下的 `FlashScratch.swiftpm` 文件夹，通过以下任一方式传到 iPad 的「文件（Files）」App 中：

- **方法 A（推荐，云盘）**：将 `FlashScratch.swiftpm` 整个文件夹压缩为 `FlashScratch.swiftpm.zip`（或直接上传文件夹），通过浏览器登录 [iCloud.com](https://www.icloud.com/) 传到 iCloud Drive（或 OneDrive / 百度网盘等）。
- **方法 B（聊天传输）**：在 Windows 上将 `FlashScratch.swiftpm` 打包成 `.zip` 压缩包，通过微信/QQ 文件传输助手发送到 iPad，在 iPad 上选择「保存到文件」。
- **方法 C（USB 数据线）**：通过 Windows 上的 **Apple Devices（Apple 设备）** 或 iTunes 文件共享传入 iPad。

> **注意**：如果在 iPad「文件」App 中传入的是 `.zip`，请轻点一次解压；确认解压后得到的文件夹名称以 **`.swiftpm`** 结尾（即 `FlashScratch.swiftpm`），且内部直接包含 `Package.swift`、`App/`、`Canvas/` 等目录与 `Assets.xcassets/`。

### 第 2 步：在 iPad 安装并打开 Swift Playgrounds

1. 确保 iPad 已升级至 **iPadOS 18.0 或更高版本**（与 `Package.swift` 中的 `.iOS("18.0")` 一致）。
2. 在 iPad App Store 搜索并免费下载 Apple 官方的 **Swift Playgrounds**。
3. 打开 iPad「文件」App，找到 `FlashScratch.swiftpm` 直接轻点打开（或在 Swift Playgrounds 首页选择从文件夹打开 `FlashScratch.swiftpm`）。
4. 等待 Swift Playgrounds 加载包完成后，点击右上角的 **运行（▶）** 按钮，即可立即全屏使用 Apple Pencil 在无限草稿纸上书写、贴图与销毁。

> **重要提示：Swift Playgrounds 与 Xcode 在 `AppIntents` 上的差异**
>
> Apple 的 **Swift Playgrounds** 在运行 `.swiftpm` 工程时，通常**不会执行 Xcode 构建流程中的 `ExtractAppIntentsMetadata` 元数据提取步骤**。因此：
> - 在 Swift Playgrounds 中直接运行 App 时，**画布书写、Apple Pencil 自动切换、`📋 贴图`、`⚡ 捷径设置` 引导页和 `🗑️ 销毁` 等核心功能均可正常真机运行**；
> - 但 iPad 的「快捷指令（Shortcuts）」App 可能无法从 Swift Playgrounds 临时运行包中自动扫描出 **`Open Screenshot in FlashScratch`**（`OpenScreenshotScratchpadIntent`）和 **`Open FlashScratch`**（`OpenBlankScratchpadIntent`）动作。
> - 如需完整启用系统「快捷指令」联动、分发 TestFlight 或提交 App Store，请使用下文 **方式二（GitHub Actions 云端 macOS / Xcode）** 进行完整构建与签名打包。

---

## 方式二：零 Mac 使用 GitHub Actions 自动验证与 TestFlight / App Store 打包

### 1. 推送代码到 GitHub 自动运行全部单元测试

仓库已内置 [`.github/workflows/ios-ci.yml`](.github/workflows/ios-ci.yml)，每次 `push` 或 `pull_request` 都会在 GitHub 提供的免费 **`macos-latest`** 云端环境自动执行：

1. 检出仓库并选择 Xcode 16+；
2. 通过 Homebrew 安装 `xcodegen`；
3. 运行 `xcodegen generate`，根据 `project.yml` 自动生成 `FlashScratch.xcodeproj`；
4. 运行 `plutil -lint` 校验 `FlashScratch/Info.plist` 和 `FlashScratch/PrivacyInfo.xcprivacy`；
5. 自动查找可用的 iPad Simulator（优先 `iPad Pro 13-inch`），执行 `xcodebuild test` 运行 `FlashScratchTests` 下的全部 5 个测试套件（`CaptureStorageTests`、`InfiniteCanvasMathTests`、`ScratchpadStoreTests`、`SmokeTests`、`WorldUndoCoordinatorTests`）；
6. 执行 `xcodebuild archive ... CODE_SIGNING_ALLOWED=NO`，并将 `FlashScratch.app` 打包为无签名 **`FlashScratch.ipa`** 上传为 Workflow Artifact（`FlashScratch-unsigned-ipa`）。

你只需在 GitHub 仓库的 **Actions** 标签页即可直接查看云端 Xcode 编译与测试结果，并下载无签名 `FlashScratch.ipa`，全程无需本地 Mac。

### 2. 零成本免费个人自签安装到 iPad（Windows + 免费 Apple ID，推荐期末周/临时自用）

无需 $99 开发者账号，将项目推送到 GitHub 后即可生成可调用系统「快捷指令」的独立 App：

1. 在 GitHub 仓库 **Actions** 页面打开最新一次成功的 **`iOS CI`** 运行记录，在底部 **Artifacts** 区域下载 **`FlashScratch-unsigned-ipa`**，在 Windows 解压得到 **`FlashScratch.ipa`**。
2. 在 Windows 上安装 **Sideloadly** 或 **AltStore / SideStore**，用一根数据线连接 iPad（或配置同 Wi-Fi 无线连接）。
3. 打开 Sideloadly / AltStore，拖入 `FlashScratch.ipa` 并登录你自己的**免费普通 Apple ID**，点击开始即可自动签名并安装到 iPad 桌面。
4. 安装后在 iPad 打开 **「设置 → 隐私与安全性 → 开发者模式」** 并开启（按提示重启一次），再进入 **「设置 → 通用 → VPN 与设备管理」** 信任你的开发者证书，即可正常打开并使用 **Open Screenshot in FlashScratch** 快捷指令。

> **说明**：使用个人免费 Apple ID 自签名的 App 有效期为 **7 天**（同一设备免费自签上限 3 个 App）；过期后在 Windows 用 Sideloadly 重新签名或通过 AltStore / SideStore 续签即可恢复，笔记需求若仅集中在期末周使用也非常够用。

### 3. 长期免续签（TestFlight）或正式上架 App Store

如果你希望摆脱 7 天重签限制，或需要正式上架 App Store：

如果你需要把完整带 `AppIntents` 的版本安装到自己的 iPad 日常看课使用，或正式上架 App Store：

1. 注册 **Apple Developer Program**（个人开发者账号，年费 $99）并在 [App Store Connect](https://appstoreconnect.apple.com/) 创建 App（Bundle ID 对应 `project.yml` 中的 `com.flashscratch.app`，也可按需修改为你的唯一 Bundle ID）。
2. 在 App Store Connect 生成 **App Store Connect API Key**（`.p8`）以及分发证书（可通过 GitHub Actions + Fastlane Match 或在云端 Mac workflow 中配置 Secrets）。
3. 可基于现有 `.github/workflows/ios-ci.yml` 增加打包 Job，或使用 **Xcode Cloud**：在 `macos-latest` 上先运行 `xcodegen generate`，再执行 `xcodebuild archive` 与 `xcodebuild -exportArchive` 导出 `.ipa` 并上传至 App Store Connect。
4. 上传后在 iPad 上安装免费 **TestFlight** App，即可下载包含完整 **AppIntents（快捷指令）** 的签名版 FlashScratch；若需公开发布，提交审核时可直接复制 [`docs/superpowers/plans/REVIEW_NOTES.md`](docs/superpowers/plans/REVIEW_NOTES.md) 中的英文审核备注。

---

## 30 秒配好「快捷指令」一键截屏看课（B站 / 雨课堂 + Slide Over）

应用内置的 **`⚡ 捷径设置`**（`ShortcutSetupSheetView`）也提供了完整步骤，按下面操作 30 秒即可配好：

### 第 1 步：在「快捷指令」App 新建 2 步指令

1. 打开 iPad 系统自带的 **「快捷指令（Shortcuts）」** App，点击右上角 **+** 新建快捷指令。
2. 添加第 1 个动作：**`拍摄屏幕快照`**（在快捷指令中搜索「快照」或英文 `Take Screenshot`）。
   - 该动作会直接捕获当前画面传给下一步，**不会**自动存入系统相册；若你的系统版本展开后可见「显示预览（Show Preview）」开关，请保持关闭。
3. 添加第 2 个动作：搜索 **`FlashScratch`** 或 **`Open Screenshot in FlashScratch`** 并选择 **`Open Screenshot in FlashScratch`**（注意：仅安装 `.ipa` 独立 App 后才会出现在快捷指令列表中；当前未附带 `.lproj` / `.xcstrings` 中文本地化资源，中文 iPadOS 下也会显示英文标题），参数保持默认的「屏幕快照」。
4. 顺手可给指令改名为 `瞬时演算` 或 `截屏算题`。

### 第 2 步：绑定最顺手的触发方式（三选一）

- **辅助触控（小白点轻点一下）**：打开「设置 → 辅助功能 → 触控 → 辅助触控 → 自定操作 → 轻点一下」，选择刚建好的快捷指令。
- **Apple Pencil Pro 轻捏**：打开「设置 → Apple Pencil → 轻捏 → 快捷指令」，绑定该指令；看网课途中握笔轻捏即可抓题推导。
- **控制中心按钮**：从屏幕右上角下滑打开控制中心，点左上角 **+** 添加「快捷指令」控件并选择该指令。

### 第 3 步：Slide Over 侧拉浮窗看课流程

1. 先把 FlashScratch 以 **Slide Over（侧拉浮窗，`320 pt` 宽度）** 的形式停靠在 B站 / 雨课堂等看课 App 上方，向右滑出隐藏。
2. 遇到需要推导的例题或板书时，轻点小白点（或轻捏 Pencil Pro）触发快捷指令。
3. FlashScratch 自动带着当前屏幕截图弹到最前，直接用 Apple Pencil 在图上或四周空白无限画布演算。
4. 算完点击顶部红色 **`🗑️ 销毁`**，再用手指把 Slide Over 浮窗向右一甩收起，无缝继续听课。

> **关于 DRM 版权加密画面的说明**：部分严格启用了 DRM 版权保护的付费加密视频或课程，受 iPadOS 系统安全策略限制，系统 `拍摄屏幕快照` 可能捕获为黑屏画面；此时可使用顶部 **`📋 贴图`** 粘贴题目图片，或直接将 FlashScratch 当作纯白无限草稿纸演算。
