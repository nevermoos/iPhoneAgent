// iPhoneAgent · UI Layer
// 分析照片详情页：从照片页右上角「分析照片」进入，展示分析状态、
// 实时进度（已处理 / 总数）与开始 / 暂停 / 继续操作。退出本页默认暂停分析。

import SwiftUI

struct AnalysisDetailView: View {
    @ObservedObject private var scheduler: AnalysisScheduler

    init(scheduler: AnalysisScheduler = AppContainer.shared.scheduler) {
        self.scheduler = scheduler
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                statusCard
                progressCard
                actionButton
            }
            .padding(.horizontal, Theme.spacing)
            .padding(.top, 16)
            .padding(.bottom, 30)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("分析照片")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onDisappear {
            // 退出本页默认暂停分析（用户离开即停止后台消耗）。
            if scheduler.isRunning {
                scheduler.pause()
            }
        }
    }

    // MARK: - 状态卡

    private var statusCard: some View {
        let p = scheduler.progress
        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.accent)
                    .frame(width: 48, height: 48)
                Image(systemName: statusIcon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(statusTitle)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(statusSubtitle)
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
    }

    // MARK: - 进度卡

    private var progressCard: some View {
        let p = scheduler.progress
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("分析进度")
                    .font(Theme.fontHeadline)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("\(Int(p.fraction * 100))%")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
            ProgressView(value: p.fraction)
                .tint(Theme.accent)
                .frame(height: 8)
                .scaleEffect(x: 1, y: 1.6, anchor: .center)
            HStack {
                Text("已处理 \(p.processedCount) 张")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Text("共 \(p.totalCount) 张")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
    }

    // MARK: - 操作按钮

    private var actionButton: some View {
        Button {
            switch scheduler.progress.status {
            case .running:
                scheduler.pause()
            case .paused:
                scheduler.resume()
            case .idle:
                scheduler.start()
            case .completed:
                scheduler.restart()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: actionIcon)
                    .font(.system(size: 15, weight: .semibold))
                Text(actionTitle)
                    .font(.system(size: 16, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 状态文案

    private var statusIcon: String {
        switch scheduler.progress.status {
        case .idle: return "sparkles"
        case .running: return "hourglass"
        case .paused: return "pause.fill"
        case .completed: return "checkmark"
        }
    }

    private var statusTitle: String {
        switch scheduler.progress.status {
        case .idle: return "尚未开始分析"
        case .running: return "正在分析照片"
        case .paused: return "已暂停"
        case .completed: return "分析完成"
        }
    }

    private var statusSubtitle: String {
        let p = scheduler.progress
        switch p.status {
        case .idle:
            return "点击下方按钮，扫描相册并识别人脸与场景。"
        case .running:
            return "正在扫描照片并识别人脸 / 场景，可随时暂停。"
        case .paused:
            return "已处理 \(p.processedCount) 张，可继续分析。"
        case .completed:
            return "共分析 \(p.processedCount) 张照片，人物与场景已归类。"
        }
    }

    private var actionTitle: String {
        switch scheduler.progress.status {
        case .idle: return "开始分析"
        case .running: return "暂停分析"
        case .paused: return "继续分析"
        case .completed: return "重新分析"
        }
    }

    private var actionIcon: String {
        switch scheduler.progress.status {
        case .running: return "pause.fill"
        default: return "play.fill"
        }
    }
}
