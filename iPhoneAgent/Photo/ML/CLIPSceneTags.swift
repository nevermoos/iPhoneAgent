// CLIPSceneTags.swift
// 60 个高频照片场景/tag 关键词，用 Chinese-CLIP 零样本多标签分类。
//
// 标签来源：主流相册产品（Apple 照片「精选时刻」、华为图库「发现」等）的常见分类
// + 普通人手机相册的真实构成（人像/美食/截图/证件/小票/宠物/穿搭/健身/旅行等）。
//
// Chinese-CLIP 文本塔原生支持中文，clipPrompt 直接用中文描述（「一张…的照片」风格），
// 无需旧版 MobileCLIP 时代的英文 prompt。一张照片可命中多个 tag（多标签，按置信度取 top-K）。

import Foundation

/// CLIP 场景标签定义（中文展示名 + Chinese-CLIP 编码的中文 prompt）。
struct CLIPSceneTag: Identifiable, Hashable {
    /// 稳定 ID（用于 SceneTag.tagID）。
    let id: String
    /// 中文展示名（用于 UI 与 SceneTag.label）。
    let label: String
    /// Chinese-CLIP 编码的中文 prompt（「一张…的照片」风格）。
    let clipPrompt: String

    init(id: String, label: String, clipPrompt: String) {
        self.id = id
        self.label = label
        self.clipPrompt = clipPrompt
    }
}

/// 60 个高频照片场景/tag 关键词清单。
enum CLIPSceneTagCatalog {

    /// 全部标签（按类别分组排列）。
    static let all: [CLIPSceneTag] = [
        // --- 人物类 ---
        CLIPSceneTag(id: "person",        label: "人物",    clipPrompt: "一张人物照片"),
        CLIPSceneTag(id: "group",         label: "合影",    clipPrompt: "一张多人合影"),
        CLIPSceneTag(id: "selfie",        label: "自拍",    clipPrompt: "一张自拍照"),
        CLIPSceneTag(id: "child",         label: "儿童",    clipPrompt: "一张小孩或婴儿的照片"),
        CLIPSceneTag(id: "id-photo",      label: "证件照",  clipPrompt: "一张证件照"),
        CLIPSceneTag(id: "pet",           label: "宠物",    clipPrompt: "一张宠物照片"),
        CLIPSceneTag(id: "cat",           label: "猫",      clipPrompt: "一张猫的照片"),
        CLIPSceneTag(id: "dog",           label: "狗",      clipPrompt: "一张狗的照片"),

        // --- 风景/自然类 ---
        CLIPSceneTag(id: "landscape",     label: "风景",    clipPrompt: "一张自然风景照片"),
        CLIPSceneTag(id: "mountain",      label: "山脉",    clipPrompt: "一张山的照片"),
        CLIPSceneTag(id: "ocean",         label: "海洋",    clipPrompt: "一张大海或海边的照片"),
        CLIPSceneTag(id: "forest",        label: "森林",    clipPrompt: "一张森林或树林的照片"),
        CLIPSceneTag(id: "sky",           label: "天空",    clipPrompt: "一张天空的照片"),
        CLIPSceneTag(id: "sunset",        label: "日落",    clipPrompt: "一张日落的照片"),
        CLIPSceneTag(id: "sunrise",       label: "日出",    clipPrompt: "一张日出的照片"),
        CLIPSceneTag(id: "night",         label: "夜景",    clipPrompt: "一张夜晚拍摄的照片"),
        CLIPSceneTag(id: "flower",        label: "花卉",    clipPrompt: "一张花卉特写照片"),
        CLIPSceneTag(id: "beach",         label: "海滩",    clipPrompt: "一张海滩的照片"),
        CLIPSceneTag(id: "snow",          label: "雪景",    clipPrompt: "一张雪景照片"),
        CLIPSceneTag(id: "rain",          label: "雨天",    clipPrompt: "一张雨天的照片"),
        CLIPSceneTag(id: "fireworks",     label: "烟花",    clipPrompt: "一张烟花的照片"),

        // --- 时间/光照类 ---
        CLIPSceneTag(id: "golden-hour",   label: "黄金时刻", clipPrompt: "一张黄昏暖光的照片"),
        CLIPSceneTag(id: "daytime",       label: "白天",    clipPrompt: "一张白天拍摄的照片"),
        CLIPSceneTag(id: "indoor",        label: "室内",    clipPrompt: "一张室内拍摄的照片"),
        CLIPSceneTag(id: "outdoor",       label: "户外",    clipPrompt: "一张户外拍摄的照片"),

        // --- 活动/场景类 ---
        CLIPSceneTag(id: "travel",        label: "旅行",    clipPrompt: "一张旅行景点的照片"),
        CLIPSceneTag(id: "city",          label: "城市",    clipPrompt: "一张城市街景照片"),
        CLIPSceneTag(id: "building",      label: "建筑",    clipPrompt: "一张建筑物的照片"),
        CLIPSceneTag(id: "wedding",       label: "婚礼",    clipPrompt: "一张婚礼照片"),
        CLIPSceneTag(id: "party",         label: "聚会",    clipPrompt: "一张聚会庆祝的照片"),
        CLIPSceneTag(id: "graduation",    label: "毕业",    clipPrompt: "一张毕业照"),
        CLIPSceneTag(id: "sports",        label: "运动",    clipPrompt: "一张运动比赛的照片"),
        CLIPSceneTag(id: "concert",       label: "演唱会",  clipPrompt: "一张演唱会现场照片"),
        CLIPSceneTag(id: "gym",           label: "健身",    clipPrompt: "一张健身房锻炼的照片"),
        CLIPSceneTag(id: "hiking",        label: "徒步",    clipPrompt: "一张徒步登山的照片"),
        CLIPSceneTag(id: "camping",       label: "露营",    clipPrompt: "一张户外露营的照片"),
        CLIPSceneTag(id: "exhibition",    label: "展览",    clipPrompt: "一张展览馆或博物馆的照片"),
        CLIPSceneTag(id: "hotel",         label: "酒店",    clipPrompt: "一张酒店房间的照片"),
        CLIPSceneTag(id: "transit",       label: "机场车站", clipPrompt: "一张机场或车站的照片"),

        // --- 物品/静物类 ---
        CLIPSceneTag(id: "food",          label: "美食",    clipPrompt: "一张美食照片"),
        CLIPSceneTag(id: "coffee",        label: "咖啡",    clipPrompt: "一张咖啡的照片"),
        CLIPSceneTag(id: "drink",         label: "饮品",    clipPrompt: "一张饮品的照片"),
        CLIPSceneTag(id: "car",           label: "汽车",    clipPrompt: "一张汽车的照片"),
        CLIPSceneTag(id: "book",          label: "书籍",    clipPrompt: "一张书籍的照片"),
        CLIPSceneTag(id: "art",           label: "艺术品",  clipPrompt: "一张绘画艺术品的照片"),
        CLIPSceneTag(id: "outfit",        label: "穿搭",    clipPrompt: "一张服装穿搭的照片"),

        // --- 拍照类型/屏幕内容类 ---
        CLIPSceneTag(id: "screenshot",    label: "截图",    clipPrompt: "一张手机应用截图"),
        CLIPSceneTag(id: "chat-snap",     label: "聊天记录", clipPrompt: "一张聊天记录截图"),
        CLIPSceneTag(id: "meme",          label: "表情包",  clipPrompt: "一张表情包图片"),
        CLIPSceneTag(id: "document",      label: "文档",    clipPrompt: "一张文件文档的照片"),
        CLIPSceneTag(id: "receipt",       label: "小票",    clipPrompt: "一张小票或发票的照片"),
        CLIPSceneTag(id: "macro",         label: "微距",    clipPrompt: "一张微距特写照片"),
        CLIPSceneTag(id: "portrait",      label: "人像",    clipPrompt: "一张人像特写照片"),
        CLIPSceneTag(id: "black-white",   label: "黑白",    clipPrompt: "一张黑白照片"),

        // --- 季节/节日类 ---
        CLIPSceneTag(id: "spring",        label: "春天",    clipPrompt: "一张春天花开的照片"),
        CLIPSceneTag(id: "summer",        label: "夏天",    clipPrompt: "一张夏天的照片"),
        CLIPSceneTag(id: "autumn",        label: "秋天",    clipPrompt: "一张秋天落叶的照片"),
        CLIPSceneTag(id: "winter",        label: "冬天",    clipPrompt: "一张冬天的照片"),
        CLIPSceneTag(id: "holiday",       label: "节日",    clipPrompt: "一张节日庆祝的照片"),
        CLIPSceneTag(id: "birthday",      label: "生日",    clipPrompt: "一张生日蛋糕庆祝的照片"),
    ]

    /// 按 id 索引快速查找。
    static let byID: [String: CLIPSceneTag] = {
        var d: [String: CLIPSceneTag] = [:]
        for t in all { d[t.id] = t }
        return d
    }()
}
