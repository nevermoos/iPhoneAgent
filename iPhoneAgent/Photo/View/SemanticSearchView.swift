// SemanticSearchView.swift
// 语义搜索页：用户输入文本描述，MobileCLIP text encoder 编码后与 Core Data 中所有照片
// CLIP image embedding 对比，返回最相似的 5 张照片。
//
// 与关键词搜索的区别：CLIP 把文本和图像映射到同一语义空间，
// 即使照片没有人工打标签也能按语义匹配（如「黄昏的晚霞」→ 日落照片）。

import SwiftUI
import Photos

struct SemanticSearchView: View {
    @StateObject private var vm: SemanticSearchViewModel

    init() {
        let container = AppContainer.shared
        _vm = StateObject(wrappedValue: SemanticSearchViewModel(
            service: container.semanticSearch,
            photoLibrary: PhotoLibraryManager.shared
        ))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                searchCard
                if vm.hasSearched {
                    resultsSection
                } else {
                    suggestionsSection
                }
            }
            .padding(.top, 16)
            .padding(.bottom, 30)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("语义搜索")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarHidden(false)
        .toolbar(.hidden, for: .tabBar)
    }

    // MARK: - 搜索卡

    private var searchCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                TextField("描述你想找的照片", text: $vm.query, axis: .vertical)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1...3)
                    .submitLabel(.search)
                    .onSubmit { Task { await vm.search() } }
                if !vm.query.isEmpty {
                    Button {
                        vm.query = ""
                        vm.results = []
                        vm.hasSearched = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            .padding(12)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 1)
            )

            Button {
                Task { await vm.search() }
            } label: {
                HStack(spacing: 6) {
                    if vm.isSearching {
                        ProgressView().tint(.white).scaleEffect(0.8)
                    }
                    Text(vm.isSearching ? "搜索中…" : "搜索")
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background {
                    if vm.isSearching || vm.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Theme.accent.opacity(0.5)
                    } else {
                        Theme.accentGradient
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(vm.isSearching || vm.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, Theme.spacing)
    }

    // MARK: - 建议词

    private var suggestionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("试试搜索")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
                .padding(.horizontal, Theme.spacing)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                ForEach(vm.suggestions, id: \.self) { suggestion in
                    Button {
                        vm.query = suggestion
                        Task { await vm.search() }
                    } label: {
                        Text(suggestion)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Theme.surface, in: Capsule())
                            .overlay(Capsule().stroke(Theme.hairline, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.spacing)
        }
    }

    // MARK: - 结果网格

    private var resultsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 翻译说明：中文查询命中词典后展示「已理解为」。
            if !vm.understoodLabels.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "character.bubble")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.accent)
                    Text("已理解为：\(vm.understoodLabels.joined(separator: "、"))")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(.horizontal, Theme.spacing)
            }

            // 中文查询词典未命中：明确提示（而不是返回随机结果）。
            if vm.translationMissed && !vm.isSearching {
                VStack(spacing: 6) {
                    Image(systemName: "character.bubble")
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                    Text("暂时听不懂这个描述")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                    Text("试试更常见的描述词，比如「晚霞」「合影」「美食」，\n或直接用英文描述（英文原生支持）。")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
                .padding(.horizontal, Theme.spacing)
            } else {
                HStack {
                    Text("最匹配的 \(vm.results.count) 张")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                    Spacer()
                }
                .padding(.horizontal, Theme.spacing)

                if vm.isSearching {
                    HStack {
                        Spacer()
                        ProgressView().tint(Theme.accent)
                        Spacer()
                    }
                    .padding(.vertical, 40)
                } else if vm.results.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "photo.badge.magnifyingglass")
                            .font(.system(size: 28, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                        Text("未找到匹配照片")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Text("尝试更换描述词，或先完成相册分析以建立图片索引。")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                } else {
                    VStack(spacing: 10) {
                        ForEach(Array(vm.results.enumerated()), id: \.element.id) { idx, result in
                            resultCard(result, rank: idx + 1)
                        }
                    }
                    .padding(.horizontal, Theme.spacing)
                }
            }
        }
    }

    private func resultCard(_ result: SemanticSearchResult, rank: Int) -> some View {
        let image = vm.thumbnail(for: result.localIdentifier)
        return HStack(spacing: 12) {
            ZStack(alignment: .topLeading) {
                if let image = image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 88, height: 88)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.surface)
                        .frame(width: 88, height: 88)
                        .overlay(
                            ProgressView().tint(Theme.textSecondary)
                        )
                }
                Text("\(rank)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(Theme.accent, in: Circle())
                    .padding(4)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("相似度 \(Int(result.score * 100))%")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(result.localIdentifier.prefix(12) + "…")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(Theme.textSecondary)
            }

            Spacer()
        }
        .padding(12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
    }
}
