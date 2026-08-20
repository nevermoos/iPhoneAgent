// iPhoneAgent · App Layer
// 应用入口。依赖通过 AppEnvironment.shared 单例在视图与意图间共享。
// 同时注册相册后台分析任务（断点续算 / 每日增量）。

import SwiftUI
import BackgroundTasks

@main
struct iPhoneAgentApp: App {

    init() {
        // 注册后台分析任务（断点续算 / 每日增量）。
        BackgroundTaskConfig.register()
        // 监听系统下发的后台任务并驱动分析管线。
        NotificationCenter.default.addObserver(
            forName: .backgroundAnalysisTaskReceived, object: nil, queue: .main
        ) { note in
            guard let task = note.object as? BGProcessingTask else { return }
            BackgroundAnalysisScheduler.shared.handle(task, pipeline: AppContainer.shared.pipeline)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
        }
    }
}
