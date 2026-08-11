// iPhoneAgent · App Layer
// 应用入口。依赖通过 AppEnvironment.shared 单例在视图与意图间共享。

import SwiftUI

@main
struct iPhoneAgentApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
