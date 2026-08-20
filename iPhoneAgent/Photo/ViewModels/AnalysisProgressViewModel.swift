// AnalysisProgressViewModel.swift
// 转发 AnalysisScheduler 的进度与运行状态给视图。

import Combine
import Foundation

final class AnalysisProgressViewModel: ObservableObject {

    let scheduler: AnalysisScheduler
    private var cancellables = Set<AnyCancellable>()

    /// 实时读取调度器的运行状态（避免存储副本导致过期）。
    var isRunning: Bool { scheduler.isRunning }
    var progress: AnalysisProgressValue { scheduler.progress }

    init(scheduler: AnalysisScheduler) {
        self.scheduler = scheduler
        scheduler.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    func start() { scheduler.start() }
    func pause() { scheduler.pause() }
    func resume() { scheduler.resume() }
}
