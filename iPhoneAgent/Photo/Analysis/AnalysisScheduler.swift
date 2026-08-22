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
    /// 运行代际计数：每次 start/restart/pause 递增。
    /// 旧 Operation 的 completionBlock 是异步派发到主线程的，可能在新一轮运行
    /// 已开始后才执行——若不区分代际，会把新运行的 isRunning 错误置回 false
    /// （表现为「点了继续又开始，但按钮状态乱跳」）。completion 只处理自己代际的收尾。
    private var runGeneration = 0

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
                guard let self else { return }
                // 丢弃迟到的 running 通知：pause() 同步置 paused 后，pipeline 在退出前
                // post 的最后一条 running 进度可能仍排在主队列里晚到，
                // 不过滤会把 UI 状态从「已暂停」错误翻回「正在分析」。
                if !self.isRunning && latest.status == .running { return }
                self.progress = latest
            }
            .store(in: &cancellables)

        // 退后台 / 切换 APP（含下拉控制中心等失活场景）自动暂停分析：
        // iOS 后台 CPU 时间受限，长任务继续跑只会被系统冻结、留下脏进度，
        // 主动暂停 + 断点续算才是正确姿势。
        NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)
            .merge(with: NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.pauseIfRunning()
            }
            .store(in: &cancellables)

        Task { await reloadProgress() }
    }

    /// 开始分析（若已达上限或不可运行则忽略）。
    func start() {
        guard !isRunning else { return }
        guard canRun() else { return }
        isRunning = true
        runGeneration += 1
        let gen = runGeneration
        let op = AnalysisOperation(pipeline: pipeline)
        currentOp = op
        op.completionBlock = { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.runGeneration == gen else { return }
                self.currentOp = nil
                self.isRunning = false
                Task { await self.reloadProgress() }
            }
        }
        queue.addOperation(op)
    }

    /// 重新整理：清空已有分析结果后全量重算（供进度卡「重新整理」按钮调用）。
    func restart() {
        guard !isRunning else { return }
        guard canRun() else { return }
        isRunning = true
        runGeneration += 1
        let gen = runGeneration
        let op = AnalysisOperation(pipeline: pipeline, resetFirst: true)
        currentOp = op
        op.completionBlock = { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.runGeneration == gen else { return }
                self.currentOp = nil
                self.isRunning = false
                Task { await self.reloadProgress() }
            }
        }
        queue.addOperation(op)
    }

    /// 暂停（取消正在运行的 Operation 的 Task，进度记为 paused 以便续算）。
    ///
    /// 生效链路（三层，全部同步/立即）：
    ///   1. currentOp.cancel() → Operation 内部 Task.cancel()
    ///      → pipeline 循环在「批/张/照片内」三级检查 Task.isCancelled，立即退出
    ///      → pipeline 在退出前把真实进度（processed）以 paused 状态落盘；
    ///   2. UI 状态同步翻转（@Published 主线程立即重绘，按钮文案即时变化）；
    ///   3. runGeneration 递增，使旧 Operation 的 completionBlock 失效——
    ///      它是异步派发回主线程的，若不失效会在新一轮运行开始后把 isRunning 错误置回 false。
    func pause() {
        // 1) 同步取消当前 Operation 的 Task + 排队 Operation（主线程，立即生效）。
        currentOp?.cancel()
        queue.cancelAllOperations()
        queue.isSuspended = false

        // 2) 同步刷新 UI 状态（@Published，主线程立即触发重绘，按钮文案即时变化）。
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

        // 3) 使旧 Operation 的 completionBlock 失效（防止其晚到把新运行状态改坏）。
        runGeneration += 1

        // 4) 兜底持久化：用当前 UI 快照落盘 paused（不 load——避免读到中间态把进度回退）。
        //    权威值由 pipeline 取消退出路径写入（processed 为真实完成数），此处仅兜底。
        Task {
            try? await progressRepo.save(updated)
        }
    }

    /// 仅在运行中才暂停（退后台 / 切 APP 通知回调用）。
    func pauseIfRunning() {
        guard isRunning else { return }
        pause()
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
