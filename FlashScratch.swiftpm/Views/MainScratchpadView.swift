import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Top-level scratchpad screen composing the infinite PencilKit canvas, adaptive control bar, photo/clipboard paste, and toast notifications.
struct MainScratchpadView: View {
    @Bindable var store: ScratchpadStore
    var onViewportReady: (@MainActor () -> Void)?

    @State private var visibleWorldRect: CGRect = .zero
    @State private var isToolPickerVisible: Bool = true
    @State private var showSetupSheet: Bool = false
    @State private var isPhotosPickerPresented: Bool = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var hasNotifiedViewportReady: Bool = false
    @State private var photoLoadTask: Task<Void, Never>?

    init(store: ScratchpadStore, onViewportReady: (@MainActor () -> Void)? = nil) {
        self._store = Bindable(wrappedValue: store)
        self.onViewportReady = onViewportReady
    }

    var body: some View {
        ZStack {
            Color.white
                .ignoresSafeArea()

            GeometryReader { proxy in
                InfiniteScratchpadRepresentable(
                    store: store,
                    visibleWorldRect: $visibleWorldRect,
                    isToolPickerVisible: $isToolPickerVisible
                )
                .onAppear {
                    handleViewportSizeChange(proxy.size)
                }
                .onChange(of: proxy.size) { _, newSize in
                    handleViewportSizeChange(newSize)
                }
            }
            .ignoresSafeArea()
        }
        .overlay(alignment: .top) {
            VStack(spacing: 8) {
                TopControlBarView(
                    store: store,
                    isToolPickerVisible: $isToolPickerVisible,
                    availableWidth: store.latestViewportSize.width,
                    onShowSetup: { showSetupSheet = true },
                    onPasteFromClipboard: handlePasteFromClipboard,
                    onPickFromPhotos: { isPhotosPickerPresented = true },
                    onClearAndReturn: handleClearAndReturn
                )
                .padding(.top, 8)
                .padding(.horizontal, store.latestViewportSize.width < 520 ? 8 : 16)

                if let toastMessage = store.toastMessage {
                    toastPill(message: toastMessage)
                        .padding(.horizontal, 16)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.toastMessage)
        .task(id: store.toastRevision) { [store] in
            let capturedRevision = store.toastRevision
            guard store.toastMessage != nil else {
                return
            }
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled,
                  store.toastRevision == capturedRevision,
                  store.toastMessage != nil else {
                return
            }
            withAnimation(.easeOut(duration: 0.2)) {
                store.toastMessage = nil
            }
        }
        .photosPicker(
            isPresented: $isPhotosPickerPresented,
            selection: $selectedPhotoItem,
            matching: .images,
            photoLibrary: .shared()
        )
        .onChange(of: selectedPhotoItem) { _, newItem in
            handleSelectedPhotoItem(newItem)
        }
        .onChange(of: store.resetGeneration) { _, _ in
            photoLoadTask?.cancel()
            photoLoadTask = nil
        }
        .onDisappear {
            photoLoadTask?.cancel()
            photoLoadTask = nil
        }
        .sheet(isPresented: $showSetupSheet) {
            ShortcutSetupSheetView()
        }
    }

    private func toastPill(message: String) -> some View {
        Text(message)
            .font(.footnote.weight(.medium))
            .multilineTextAlignment(.center)
            .foregroundStyle(.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
            )
            .environment(\.colorScheme, .light)
            .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 3)
    }

    private func handleViewportSizeChange(_ size: CGSize) {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else {
            return
        }
        if store.latestViewportSize != size {
            store.latestViewportSize = size
        }
        if !hasNotifiedViewportReady {
            hasNotifiedViewportReady = true
            if let onViewportReady {
                onViewportReady()
            } else {
                store.consumePendingCaptureIfAvailable(viewportSize: size)
            }
        }
    }

    private func handleSelectedPhotoItem(_ item: PhotosPickerItem?) {
        guard let item else {
            return
        }
        selectedPhotoItem = nil
        photoLoadTask?.cancel()
        let store = self.store
        let startGeneration = store.resetGeneration
        photoLoadTask = Task { @MainActor in
            let data = try? await item.loadTransferable(type: Data.self)
            guard !Task.isCancelled, store.resetGeneration == startGeneration else {
                return
            }
            guard let data, let image = CaptureStorage.decodeAndDownsample(data: data) else {
                store.toastMessage = "无法读取所选图片，当前草稿已保留"
                return
            }
            store.insertSticker(image, visibleWorldRect: self.visibleWorldRect)
        }
    }

    private func handleClearAndReturn(to target: ReturnTargetApp) {
        store.clearAll()
        let application = UIApplication.shared
        let targetURL = target.candidateURLs.first(where: { application.canOpenURL($0) })
            ?? target.candidateURLs[0]
        let store = self.store
        application.open(targetURL, options: [:]) { success in
            guard !success else {
                return
            }
            Task { @MainActor in
                store.toastMessage = target.missingAppToast
            }
        }
    }

    private func handlePasteFromClipboard() {
        let pasteboard = UIPasteboard.general
        let pasteboardTypes = pasteboard.types
        let availableTypeSet = Set(pasteboardTypes)
        let preferredImageTypes = [
            UTType.png.identifier,
            UTType.jpeg.identifier,
            UTType.heic.identifier,
            UTType.tiff.identifier,
            UTType.gif.identifier,
            UTType.webP.identifier,
            UTType.image.identifier
        ]

        let matchedType = preferredImageTypes.first(where: { availableTypeSet.contains($0) })
            ?? pasteboardTypes.first(where: { UTType($0)?.conforms(to: .image) == true })

        var sawImageData = false
        if let matchedType,
           let data = pasteboard.data(forPasteboardType: matchedType),
           !data.isEmpty {
            sawImageData = true
            if let image = CaptureStorage.decodeAndDownsample(data: data) {
                store.insertSticker(image, visibleWorldRect: visibleWorldRect)
                return
            }
        }

        if pasteboard.hasImages, let rawImage = pasteboard.image {
            if let safeImage = normalizedPasteboardImage(rawImage) {
                store.insertSticker(safeImage, visibleWorldRect: visibleWorldRect)
            } else {
                store.toastMessage = "无法读取剪贴板图片，当前草稿已保留"
            }
            return
        }

        if sawImageData || pasteboard.hasImages {
            store.toastMessage = "无法读取剪贴板图片，当前草稿已保留"
        } else {
            store.toastMessage = "剪贴板中没有图片"
        }
    }

    private func normalizedPasteboardImage(_ image: UIImage) -> UIImage? {
        let width = image.size.width
        let height = image.size.height
        let scale = image.scale
        guard width.isFinite, height.isFinite, scale.isFinite,
              width > 0, height > 0, scale > 0 else {
            return nil
        }

        let pixelWidth = width * scale
        let pixelHeight = height * scale
        let maxPixel = max(pixelWidth, pixelHeight)
        let maxAllowed = CaptureStorage.maxImagePixelDimension

        guard maxPixel > maxAllowed else {
            return image
        }

        let ratio = maxAllowed / maxPixel
        let targetSize = CGSize(
            width: max(1, floor(pixelWidth * ratio)),
            height: max(1, floor(pixelHeight * ratio))
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}
