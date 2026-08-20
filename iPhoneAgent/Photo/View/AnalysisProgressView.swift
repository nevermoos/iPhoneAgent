import SwiftUI

/// 分析进度页：展示端侧模型状态、整理进度，并支持开始 / 暂停 / 继续分析。
struct AnalysisProgressView: View {
    @StateObject private var vm = AnalysisProgressViewModel(scheduler: AppContainer.shared.scheduler)
    @State private var modelReady = false
    @State private var duplicateCount = 0

    private var actionTitle: String {
        switch vm.progress.status {
        case .idle:     return "开始分析"
        case .running:  return "暂停分析"
        case .paused:   return "继续分析"
        case .completed: return "已完成"
        }
    }

    private var statusText: String {
        switch vm.progress.status {
        case .idle:     return "尚未开始"
        case .running:  return "分析中…"
        case .paused:   return "已暂停"
        case .completed: return "整理完成"
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                PMPageHeader("分析", subtitle: "端侧模型 · 隐私不出设备")

                    modelCard
                    progressCard
                    linkCard
                }
                .padding(.vertical, 8)
            }
            .background(PMColor.background)
            .navigationBarHidden(true)
            .navigationDestination(for: Bool.self) { _ in
                DuplicateCleanupView()
            }
        .task { refresh() }
    }

    private var modelCard: some View {
        PMCard(cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    Image(systemName: "cpu")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PMColor.textTertiary)
                    Text("端侧 AI 模型")
                        .font(.pm(15, weight: .medium))
                        .foregroundStyle(PMColor.textTertiary)
                }

                VStack(spacing: 0) {
                    modelRow("人脸识别", ready: modelReady)
                    Divider().background(PMColor.divider)
                    modelRow("场景分类", ready: modelReady)
                    Divider().background(PMColor.divider)
                    modelRow("重复检测", ready: modelReady)
                }
            }
            .padding(16)
        }
        .padding(.horizontal, 20)
    }

    private func modelRow(_ name: String, ready: Bool) -> some View {
        HStack(spacing: 10) {
            Text(name)
                .font(.pm(15, weight: .regular))
                .foregroundStyle(PMColor.textPrimary)
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: ready ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(ready ? PMColor.success : PMColor.textSecondary)
                Text(ready ? "已就绪" : "准备中")
                    .font(.pm(13, weight: .regular))
                    .foregroundStyle(ready ? PMColor.textPrimary : PMColor.textSecondary)
            }
        }
        .padding(.vertical, 11)
    }

    private var progressCard: some View {
        PMCard(cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("整理进度")
                        .font(.pm(15, weight: .semibold))
                        .foregroundStyle(PMColor.textPrimary)
                    Spacer()
                    Text(statusText)
                        .font(.pm(13, weight: .regular))
                        .foregroundStyle(PMColor.textSecondary)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(PMColor.surface2)
                            .frame(height: 8)
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(PMColor.accent)
                            .frame(width: max(0, geo.size.width * CGFloat(vm.progress.fraction)), height: 8)
                    }
                }
                .frame(height: 8)

                HStack {
                    Text(formatted(vm.progress.processedCount) + " / " +
                         formatted(vm.progress.totalCount) + " 张")
                        .font(.pm(13, weight: .regular))
                        .foregroundStyle(PMColor.textSecondary)
                    Spacer()
                    Text("\(Int(vm.progress.fraction * 100))%")
                        .font(.pm(13, weight: .semibold))
                        .foregroundStyle(PMColor.accent)
                }

                PMPrimaryButton(title: actionTitle) {
                    Task { await toggle() }
                }
                .disabled(vm.progress.status == .completed)
                .opacity(vm.progress.status == .completed ? 0.5 : 1)
            }
            .padding(16)
        }
        .padding(.horizontal, 20)
    }

    private var linkCard: some View {
        NavigationLink(value: true) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(PMColor.accent.opacity(0.18))
                    .frame(width: 44, height: 44)
                    .overlay(
                        Image(systemName: "rectangle.on.rectangle")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(PMColor.accent)
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text("发现 \(duplicateCount) 组相似 / 重复")
                        .font(.pm(15, weight: .semibold))
                        .foregroundStyle(PMColor.textPrimary)
                    Text("点击前往清理，释放存储空间")
                        .font(.pm(13, weight: .regular))
                        .foregroundStyle(PMColor.textSecondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PMColor.textSecondary)
            }
            .padding(16)
            .background(PMColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(PMColor.divider, lineWidth: 1)
            )
            .padding(.horizontal, 20)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 操作

    private func refresh() {
        modelReady = AppContainer.shared.settings.modelLoaded
        Task { await loadDuplicateCount() }
    }

    private func toggle() async {
        switch vm.progress.status {
        case .running:   await vm.pause()
        case .paused:    await vm.resume()
        case .idle:      await vm.start()
        case .completed: break
        }
    }

    private func loadDuplicateCount() async {
        let ids = PhotoLibraryManager.shared.fetchAllImageLocalIdentifiers()
        guard !ids.isEmpty else { return }
        let groups = await AppContainer.shared.duplicateRepo.listGroups()
        await MainActor.run { duplicateCount = groups.count }
    }

    private func formatted(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}
