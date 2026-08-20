import SwiftUI

/// 图片墙：横向滚动展示某人的关联图片，点击放大预览。
struct ImageGalleryView: View {
    let images: [PersonImage]
    /// 当前选中的预览锚点（携带起始页索引，驱动 `TabView` 翻页定位）。
    @State private var previewAnchor: PreviewAnchor?

    var body: some View {
        Group {
            if !images.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Spacing.sm) {
                        ForEach(Array(images.enumerated()), id: \.element.id) { index, image in
                            if let ui = UIImage(data: image.imageData) {
                                Image(uiImage: ui)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 100, height: 100)
                                    .clipShape(RoundedRectangle(cornerRadius: Radius.md))
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        Haptics.selection()
                                        previewAnchor = PreviewAnchor(index: index)
                                    }
                            }
                        }
                    }
                    .padding(.horizontal, Spacing.md)
                    .padding(.vertical, Spacing.xxs)
                }
                .frame(height: 116)
            }
        }
        .fullScreenCover(item: $previewAnchor) { anchor in
            NavigationStack {
                ImagePreviewView(images: images, initialIndex: anchor.index)
            }
        }
    }
}

/// 预览锚点：携带起始页索引，使 `fullScreenCover` 内的 `TabView` 定位到所点击的图。
private struct PreviewAnchor: Identifiable {
    let id = UUID()
    let index: Int
}

/// 全屏图片预览（修复缺陷 4）：经 `fullScreenCover` + `NavigationStack` 包裹，
/// 使 `.toolbar` / 关闭按钮正常渲染；支持多图 `TabView` 翻页、pinch 缩放、双击放大、下滑关闭。
private struct ImagePreviewView: View {
    let images: [PersonImage]
    let initialIndex: Int

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentIndex: Int
    @State private var scale: CGFloat = 1.0
    @GestureState private var dragOffset: CGFloat = 0.0

    init(images: [PersonImage], initialIndex: Int) {
        self.images = images
        self.initialIndex = initialIndex
        _currentIndex = State(initialValue: initialIndex)
    }

    /// 跟随系统 Reduce Motion：开启时返回 `nil`（瞬时）。
    private var zoomAnimation: Animation? {
        AppMotion.for(reduce: reduceMotion, base: AppMotion.spring)
    }

    private var currentCaption: String {
        (images.indices.contains(currentIndex) ? images[currentIndex].caption : nil) ?? "图片"
    }

    var body: some View {
        ZStack {
            Color.appScrim.ignoresSafeArea()
            TabView(selection: $currentIndex) {
                ForEach(Array(images.enumerated()), id: \.element.id) { index, image in
                    ZoomableImage(data: image.imageData, scale: $scale)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .ignoresSafeArea()
            .animation(zoomAnimation, value: currentIndex)
        }
        .navigationTitle(currentCaption)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("关闭") { dismiss() }
                    .foregroundStyle(Color.white)
            }
        }
        .offset(y: dragOffset)
        .opacity(max(1.0 - abs(dragOffset) / 600.0, 0.4))
        .animation(zoomAnimation, value: dragOffset)
        .gesture(dismissDrag)
        .onChange(of: currentIndex) { _, _ in
            if scale != 1.0 {
                withAnimation(zoomAnimation) {
                    scale = 1.0
                }
            }
        }
    }

    /// 下滑关闭手势：仅当未缩放（scale <= 1）时生效，避免与 `TabView` 横向翻页冲突。
    private var dismissDrag: some Gesture {
        DragGesture()
            .updating($dragOffset) { value, state, _ in
                if scale <= 1.01 {
                    state = value.translation.height
                }
            }
            .onEnded { value in
                if scale <= 1.01 && value.translation.height > 100.0 {
                    dismiss()
                }
            }
    }
}

/// 可缩放手图：pinch 缩放（1×–4×）+ 双击放大 / 还原。缩放状态由父视图持有，便于统一控制下滑关闭。
private struct ZoomableImage: View {
    let data: Data?
    @Binding var scale: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lastScale: CGFloat = 1.0

    private var zoomAnimation: Animation? {
        AppMotion.for(reduce: reduceMotion, base: AppMotion.spring)
    }

    var body: some View {
        Group {
            if let data, let ui = UIImage(data: data) {
                Image(uiImage: ui)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .padding(Spacing.md)
                    .animation(zoomAnimation, value: scale)
                    .gesture(makeGesture())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// pinch 与双击同时识别：两指捏合缩放，双击在 1×/2.5× 间切换。
    private func makeGesture() -> some Gesture {
        let pinch = MagnificationGesture()
            .onChanged { value in
                scale = min(max(lastScale * value, 1.0), 4.0)
            }
            .onEnded { _ in
                if scale <= 1.01 {
                    withAnimation(zoomAnimation) { scale = 1.0 }
                    lastScale = 1.0
                } else {
                    lastScale = scale
                }
            }

        let doubleTap = TapGesture(count: 2)
            .onEnded {
                withAnimation(zoomAnimation) {
                    if scale > 1.0 {
                        scale = 1.0
                        lastScale = 1.0
                    } else {
                        scale = 2.5
                        lastScale = 2.5
                    }
                }
            }

        return pinch.simultaneously(with: doubleTap)
    }
}

#Preview {
    ImageGalleryView(images: [])
        .padding()
        .background(Color.appBackground)
}
