import SwiftUI
import Photos
import UIKit

/// 照片详情页：查看全图，展示端侧分析结果（人物分组 / 场景标签），并支持删除当前照片。
struct PhotoDetailView: View {
    let asset: PHAsset

    @StateObject private var manager = PhotoLibraryManager.shared
    @StateObject private var analysisVM = PhotoDetailAnalysisViewModel(
        photoRepo: AppContainer.shared.photoRepo
    )
    @State private var image: UIImage?
    @State private var showDeleteConfirm = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            PMSubPageBar(
                title: "照片",
                rightIcon: "trash",
                onRight: { showDeleteConfirm = true },
                rightDestructive: true
            )

            ScrollView {
                VStack(spacing: 16) {
                    heroImage

                    if hasAnyAnalysisContent {
                        analysisCard
                    }
                }
                .padding(.bottom, 32)
            }
        }
        .background(PMColor.background)
        .navigationBarHidden(true)
        .onAppear {
            loadImage()
            Task { await analysisVM.load(asset.localIdentifier) }
        }
        .alert("删除照片", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                deletePhoto()
            }
        } message: {
            Text("此操作将从相册中永久删除该照片，且无法撤销。")
        }
        // PhotoDetailView 是叶子页面（三级），无论从哪条路径进入都隐藏底部 Tab 栏。
        .toolbar(.hidden, for: .tabBar)
    }

    // MARK: - 视图组件

    private var heroImage: some View {
        ZStack {
            PMColor.surface2
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                ProgressView().tint(PMColor.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 320)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 20)
    }

    private var hasAnyAnalysisContent: Bool {
        if let a = analysisVM.analysis, a.isAnalyzed { return true }
        return !analysisVM.clusters.isEmpty
    }

    /// 端侧识别结果卡：人物 / 场景 分组展示。
    private var analysisCard: some View {
        PMCard(cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 18) {
                if !analysisVM.clusters.isEmpty {
                    section("人物") {
                        FlowLayout(spacing: 8) {
                            ForEach(analysisVM.clusters) { cluster in
                                TagBadge(text: cluster.displayName ?? "未命名")
                            }
                        }
                    }
                }

                if let a = analysisVM.analysis, !a.sceneLabels.isEmpty {
                    section("场景") {
                        FlowLayout(spacing: 8) {
                            ForEach(a.sceneLabels, id: \.self) { label in
                                TagBadge(text: label)
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.pm(13, weight: .medium))
                .foregroundStyle(PMColor.textSecondary)
            content()
        }
    }

    // MARK: - 数据加载

    private func loadImage() {
        manager.requestFullImage(for: asset) { img in
            image = img
        }
    }

    private func deletePhoto() {
        manager.delete([asset]) { success, _ in
            dismiss()
            _ = success
        }
    }
}

// MARK: - 简单流式布局（标签自动换行）

/// 一个非常轻量的「自动换行」布局：把子视图按行排列，每行填满后折到下一行。
/// 用 SwiftUI iOS 16 自带 API 没法直接做流式布局，所以这里用 GeometryReader + PreferenceKey 简单实现。
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = arrange(in: maxWidth, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height + spacing } - spacing
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: max(0, width), height: max(0, height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(in: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var x = bounds.minX
            for item in row.items {
                let size = subviews[item.index].sizeThatFits(.unspecified)
                subviews[item.index].place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var items: [(index: Int, width: CGFloat)]
        var width: CGFloat
        var height: CGFloat
    }

    private func arrange(in maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row(items: [], width: 0, height: 0)
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let projected = (current.items.isEmpty ? 0 : current.width + spacing) + size.width
            if projected > maxWidth, !current.items.isEmpty {
                rows.append(current)
                current = Row(items: [(index, size.width)], width: size.width, height: size.height)
            } else {
                current.items.append((index, size.width))
                current.width = projected
                current.height = max(current.height, size.height)
            }
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}
