// BackgroundAnalysisScheduler.swift
// 处理 BGProcessingTask：在系统授予的后台窗口内运行分析管线，并重新调度下次任务。

import BackgroundTasks
import Foundation

struct BackgroundAnalysisScheduler {

    static let shared = BackgroundAnalysisScheduler()

    /// 处理系统下发的后台任务。
    func handle(_ task: BGProcessingTask, pipeline: AnalysisPipeline, onDone: (() -> Void)? = nil) {
        task.expirationHandler = {
            task.setTaskCompleted(success: false)
        }

        let op = AnalysisOperation(pipeline: pipeline)
        op.completionBlock = {
            task.setTaskCompleted(success: true)
            BackgroundTaskConfig.schedule()
            onDone?()
        }
        OperationQueue().addOperation(op)
    }
}
