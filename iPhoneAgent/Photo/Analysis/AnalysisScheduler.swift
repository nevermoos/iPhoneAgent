// AnalysisScheduler.swift
// 分析任务调度：串行 OperationQueue（低优先级），支持暂停/恢复、充电门控，驱动 AnalysisPipeline。

import Combine
import Foundation
import UIKit

final class AnalysisScheduler: ObservableObject {

    let pipeline: AnalysisPipeline
    let progressRepo: AnalysisProgressRepository
    let settings: AppSettings

    private let queue = OperationQueue()
    /// 当前正在执行的 Operation（用于暂停时取消其内部 Task）。
    private var currentOp: AnalysisOperation?

    @Published var isRunning = false
    @Published var progress: AnalysisProgressValue

    /// 订阅分析与进度通知的可取消令牌集合。
    private var cancellables = Set<AnyCancellable>()

    init(pipeline: AnalysisPipeline, progressRepo: AnalysisProgressRepository, settings: AppSettings) {
        self.pipeline = pipeline
        self.progressRepo = progressRepo
        self.settings = settings
        self.queue.maxConcurrentOperationCount = 1
        self.queue.qualityOfService = .utility
        self.queue.name = "com.weituo.artest.analysis"
        self.progress = AnalysisProgressValue(
            singletonID: "singleton", totalCount: 0, processedCount: 0,
            status: .idle, lastProcessedLocalIdentifier: nil, faceThresholdSnapshot: 0.65
        )

        // 订阅管线进度通知：将最新进度实时写回 @Published progress（切主线程，
        // 因为 SwiftUI 在主线程读取）。此前的进度条不动，正是因为调度器从未订阅该通知。
        NotificationCenter.default.publisher(for: .analysisProgressDidUpdate)
            .compactMap { $0.object as? AnalysisProgressValue }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] latest in
                self?.progress = latest
            }
            .store(in: &cancellables)

        Task { await reloadProgress() }
    }

    /// 开始分析（若已达上限或不可运行则忽略）。
    func start() {
        guard !isRunning else { return }
        guard canRun() else { return }
        isRunning = true
        let op = AnalysisOperation(pipeline: pipeline)
        currentOp = op
        op.completionBlock = { [weak self] in
            DispatchQueue.main.async {
                self?.currentOp = nil
                self?.isRunning = false
                Task { await self?.reloadProgress() }
            }
        }
        queue.addOperation(op)
    }

    /// 重新整理：清空已有分析结果后全量重算（供进度卡「重新整理」按钮调用）。
    func restart() {
        guard !isRunning else { return }
        guard canRun() else { return }
        isRunning = true
        let op = AnalysisOperation(pipeline: pipeline, resetFirst: true)
        currentOp = op
        op.completionBlock = { [weak self] in
            DispatchQueue.main.async {
                self?.currentOp = nil
                self?.isRunning = false
                Task { await self?.reloadProgress() }
            }
        }
        queue.addOperation(op)
    }

    /// 暂停（取消正在运行的 Operation 的 Task，进度记为 paused 以便续算）。
    /// 关键修复：之前 UI 状态（isRunning/progress.status）在异步 Task 里更新，
    /// 按下暂停后按钮不会立即从「暂停分析」变为「继续分析」，给用户「按钮没反应」的感觉。
    /// 现改为：同步设置 isRunning=false 与 progress.status=.paused（主线程 @Published 立即触发重绘），
    /// 持久化保存放后台 Task（不影响 UI 响应速度）。
    func pause() {
        // 1) 同步取消当前 Operation 的 Task + 排队 Operation（主线程，立即生效）。
        currentOp?.cancel()
        queue.cancelAllOperations()
        queue.isSuspended = false

        // 2) 同步刷新 UI 状态（@Published，主线程立即触发重绘，按钮文案即时变化）。
        //    progress 持久化值由后台 Task 读取并保存，但 UI 展示的 status 先置 paused。
        let snapshot = progress
        let updated = AnalysisProgressValue(
            singletonID: snapshot.singletonID, totalCount: snapshot.totalCount,
            processedCount: snapshot.processedCount, status: .paused,
            lastProcessedLocalIdentifier: snapshot.lastProcessedLocalIdentifier,
            faceThresholdSnapshot: snapshot.faceThresholdSnapshot
        )
        self.progress = updated
        self.isRunning = false
        self.currentOp = nil

        // 3) 后台异步持久化 paused 状态（不阻塞 UI）。
        Task {
            let loaded = await progressRepo.load()
            let persisted = AnalysisProgressValue(
                singletonID: loaded.singletonID, totalCount: loaded.totalCount,
                processedCount: loaded.processedCount, status: .paused,
                lastProcessedLocalIdentifier: loaded.lastProcessedLocalIdentifier,
                faceThresholdSnapshot: loaded.faceThresholdSnapshot
            )
            try? await progressRepo.save(persisted)
        }
    }

    /// 恢复。
    func resume() {
        guard canRun() else { return }
        queue.isSuspended = false
        start()
    }

    /// 是否允许运行（充电门控）。
    private func canRun() -> Bool {
        if settings.onlyAnalyzeWhenCharging {
            let state = UIDevice.current.batteryState
            return state == .charging || state == .full
        }
        return true
    }

    private func reloadProgress() async {
        let p = await progressRepo.load()
        await MainActor.run {
            // 仅在当前进度仍处于「空闲/未启动」时才用持久化值覆盖。
            // 若在 reload 完成前已有管线通知写入了更新鲜的进度（如测试或启动期即被触发），
            // 则保留该值，避免被 CoreData 中的旧值/空值回写覆盖。
            guard self.progress.status == .idle else { return }
            self.progress = p
        }
    }
}
