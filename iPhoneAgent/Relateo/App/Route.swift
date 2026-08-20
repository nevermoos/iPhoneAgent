import Foundation

/// 人脉库导航路由（迁移自 relateo，去掉聊天 / AI 分析 / 模型管理相关 case）。
///
/// 人脉库 Tab 内的跨页面跳转统一走 `Route`，由人脉库 NavigationStack 通过
/// `navigationDestination(for: Route.self)` 统一注册目的地。
enum Route: Hashable {
    /// 人脉详情页（按 Person.id 定位）。
    case personDetail(id: UUID)
    /// 人脉编辑页（按 Person.id 定位）。
    case personEdit(id: UUID)
    /// 相册人脸聚类结果页（携带聚类分组）。
    case photoClusterResult([FaceCluster])
    /// AI 智能补全导入页。
    case aiAnalysisImport
    /// 添加人脉入口页。
    case addSource
    /// 人脉图谱页。
    case relationshipGraph
    /// 设置页（人脉设置 Tab 内由人脉库顶栏齿轮进入）。
    case settings
    /// 搜索人脉（在人脉库顶栏搜索 icon 跳转）。
    case personSearch
}
