// AnalysisOperation.swift
// 将异步的分析管线包装为并发 Operation，便于放入 OperationQueue 进行暂停/恢复/串行调度。

import Foundation

final class AnalysisOperation: Operation {

    private let pipeline: AnalysisPipeline
    /// 是否先清空已有分析结果再跑（用于「重新整理」全量重算）。
    private let resetFirst: Bool
    private var _executing = false
    private var _finished = false
    private var task: Task<Void, Never>?

    override var isAsynchronous: Bool { true }
    override var isExecuting: Bool { _executing }
    override var isFinished: Bool { _finished }

    init(pipeline: AnalysisPipeline, resetFirst: Bool = false) {
        self.pipeline = pipeline
        self.resetFirst = resetFirst
        super.init()
    }

    override func start() {
        guard !isCancelled else { finish(); return }
        willChangeValue(forKey: "isExecuting")
        _executing = true
        didChangeValue(forKey: "isExecuting")

        task = Task {
            if resetFirst {
                await pipeline.resetAll()
            }
            await pipeline.run(incremental: true)
            finish()
        }
    }

    override func cancel() {
        super.cancel()
        task?.cancel()
    }

    private func finish() {
        willChangeValue(forKey: "isExecuting")
        _executing = false
        didChangeValue(forKey: "isExecuting")
        willChangeValue(forKey: "isFinished")
        _finished = true
        didChangeValue(forKey: "isFinished")
    }
}

// Operation 在并发上下文中被捕获，需显式重述继承的 @unchecked Sendable 一致性，
// 避免 Swift 6 语言模式下报错。
extension AnalysisOperation: @unchecked Sendable {}
