// BackgroundTaskConfig.swift
// BGProcessingTask 标识与注册/调度辅助。后台任务用于断点续算与每日增量分析。

import BackgroundTasks
import Foundation

enum BackgroundTaskConfig {
    /// 后台分析任务标识（需与 Info.plist 的 BGTaskSchedulerPermittedIdentifiers 一致）。
    static let analysisTaskIdentifier = "com.weituo.artest.background-analysis"

    /// 注册后台任务处理器。
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: analysisTaskIdentifier, using: nil) { task in
            NotificationCenter.default.post(name: .backgroundAnalysisTaskReceived, object: task)
        }
    }

    /// 调度下一次后台分析（约 1 小时后，不要求联网/充电）。
    static func schedule() {
        let request = BGProcessingTaskRequest(identifier: analysisTaskIdentifier)
        request.requiresExternalPower = false
        request.requiresNetworkConnectivity = false
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // 调度失败（如已达系统上限）可忽略。
        }
    }
}

extension Notification.Name {
    static let backgroundAnalysisTaskReceived = Notification.Name("backgroundAnalysisTaskReceived")
    static let analysisProgressDidUpdate = Notification.Name("analysisProgressDidUpdate")
}
