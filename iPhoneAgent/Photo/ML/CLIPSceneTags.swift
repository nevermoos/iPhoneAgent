// CLIPSceneTags.swift
// 60 个高频照片场景/tag 关键词，用 MobileCLIP 零样本多标签分类。
//
// 标签来源：主流相册产品（Apple 照片「精选时刻」、华为图库「发现」等）的常见分类
// + 普通人手机相册的真实构成（人像/美食/截图/证件/小票/宠物/穿搭/健身/旅行等）。
//
// CLIP 零样本分类的关键：每个 tag 用 CLIP 友好的 prompt 描述（"a photo of ..." 风格），
// 而非裸关键词，让 CLIP 更准确区分。一张照片可命中多个 tag（多标签，按置信度取 top-K）。
//
// 中文 label 供 UI 展示，英文 prompt 供 CLIP 编码。

import Foundation

/// CLIP 场景标签定义（中文展示名 + CLIP 编码 prompt）。
struct CLIPSceneTag: Identifiable, Hashable {
    /// 稳定 ID（用于 SceneTag.tagID）。
    let id: String
    /// 中文展示名（用于 UI 与 SceneTag.label）。
    let label: String
    /// CLIP 编码 prompt（英文，"a photo of ..." 风格）。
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
        CLIPSceneTag(id: "person",        label: "人物",    clipPrompt: "a photo of a person"),
        CLIPSceneTag(id: "group",         label: "合影",    clipPrompt: "a group photo of people together"),
        CLIPSceneTag(id: "selfie",        label: "自拍",    clipPrompt: "a selfie photo"),
        CLIPSceneTag(id: "child",         label: "儿童",    clipPrompt: "a photo of a child or baby"),
        CLIPSceneTag(id: "id-photo",      label: "证件照",  clipPrompt: "an ID photo, passport photo or formal headshot"),
        CLIPSceneTag(id: "pet",           label: "宠物",    clipPrompt: "a photo of a pet, cat or dog"),
        CLIPSceneTag(id: "cat",           label: "猫",      clipPrompt: "a photo of a cat"),
        CLIPSceneTag(id: "dog",           label: "狗",      clipPrompt: "a photo of a dog"),

        // --- 风景/自然类 ---
        CLIPSceneTag(id: "landscape",     label: "风景",    clipPrompt: "a landscape photo of nature scenery"),
        CLIPSceneTag(id: "mountain",      label: "山脉",    clipPrompt: "a photo of mountains"),
        CLIPSceneTag(id: "ocean",         label: "海洋",    clipPrompt: "a photo of the ocean or sea"),
        CLIPSceneTag(id: "forest",        label: "森林",    clipPrompt: "a photo of a forest with trees"),
        CLIPSceneTag(id: "sky",           label: "天空",    clipPrompt: "a photo of the sky"),
        CLIPSceneTag(id: "sunset",        label: "日落",    clipPrompt: "a photo of a sunset"),
        CLIPSceneTag(id: "sunrise",       label: "日出",    clipPrompt: "a photo of a sunrise"),
        CLIPSceneTag(id: "night",         label: "夜景",    clipPrompt: "a night photo taken in the dark"),
        CLIPSceneTag(id: "flower",        label: "花卉",    clipPrompt: "a close-up photo of flowers"),
        CLIPSceneTag(id: "beach",         label: "海滩",    clipPrompt: "a photo of a beach"),
        CLIPSceneTag(id: "snow",          label: "雪景",    clipPrompt: "a photo of snow or a snowy scene"),
        CLIPSceneTag(id: "rain",          label: "雨天",    clipPrompt: "a photo of rain or a rainy day"),
        CLIPSceneTag(id: "fireworks",     label: "烟花",    clipPrompt: "a photo of fireworks in the sky"),

        // --- 时间/光照类 ---
        CLIPSceneTag(id: "golden-hour",   label: "黄金时刻", clipPrompt: "a photo taken during golden hour with warm light"),
        CLIPSceneTag(id: "daytime",       label: "白天",    clipPrompt: "a photo taken during the day"),
        CLIPSceneTag(id: "indoor",        label: "室内",    clipPrompt: "a photo taken indoors"),
        CLIPSceneTag(id: "outdoor",       label: "户外",    clipPrompt: "a photo taken outdoors"),

        // --- 活动/场景类 ---
        CLIPSceneTag(id: "travel",        label: "旅行",    clipPrompt: "a travel photo of a tourist destination"),
        CLIPSceneTag(id: "city",          label: "城市",    clipPrompt: "a photo of a city street or skyline"),
        CLIPSceneTag(id: "building",      label: "建筑",    clipPrompt: "a photo of a building or architecture"),
        CLIPSceneTag(id: "wedding",       label: "婚礼",    clipPrompt: "a wedding photo"),
        CLIPSceneTag(id: "party",         label: "聚会",    clipPrompt: "a photo of a party or celebration"),
        CLIPSceneTag(id: "graduation",    label: "毕业",    clipPrompt: "a graduation photo"),
        CLIPSceneTag(id: "sports",        label: "运动",    clipPrompt: "a photo of people playing sports"),
        CLIPSceneTag(id: "concert",       label: "演唱会",  clipPrompt: "a photo of a concert or live music event"),
        CLIPSceneTag(id: "gym",           label: "健身",    clipPrompt: "a photo of people working out in a gym"),
        CLIPSceneTag(id: "hiking",        label: "徒步",    clipPrompt: "a photo of hiking or trekking on a trail"),
        CLIPSceneTag(id: "camping",       label: "露营",    clipPrompt: "a photo of camping outdoors with a tent"),
        CLIPSceneTag(id: "exhibition",    label: "展览",    clipPrompt: "a photo taken in a museum or art exhibition"),
        CLIPSceneTag(id: "hotel",         label: "酒店",    clipPrompt: "a photo of a hotel room"),
        CLIPSceneTag(id: "transit",       label: "机场车站", clipPrompt: "a photo of an airport or train station"),

        // --- 物品/静物类 ---
        CLIPSceneTag(id: "food",          label: "美食",    clipPrompt: "a photo of food or a meal"),
        CLIPSceneTag(id: "coffee",        label: "咖啡",    clipPrompt: "a photo of a cup of coffee"),
        CLIPSceneTag(id: "drink",         label: "饮品",    clipPrompt: "a photo of a beverage or drink"),
        CLIPSceneTag(id: "car",           label: "汽车",    clipPrompt: "a photo of a car"),
        CLIPSceneTag(id: "book",          label: "书籍",    clipPrompt: "a photo of books"),
        CLIPSceneTag(id: "art",           label: "艺术品",  clipPrompt: "a photo of a painting or artwork"),
        CLIPSceneTag(id: "outfit",        label: "穿搭",    clipPrompt: "a photo of clothing, shoes or fashion outfit"),

        // --- 拍照类型/屏幕内容类 ---
        CLIPSceneTag(id: "screenshot",    label: "截图",    clipPrompt: "a screenshot of a phone or app screen"),
        CLIPSceneTag(id: "chat-snap",     label: "聊天记录", clipPrompt: "a screenshot of a chat conversation with message bubbles"),
        CLIPSceneTag(id: "meme",          label: "表情包",  clipPrompt: "a funny meme image or sticker"),
        CLIPSceneTag(id: "document",      label: "文档",    clipPrompt: "a photo of a document or paper"),
        CLIPSceneTag(id: "receipt",       label: "小票",    clipPrompt: "a photo of a receipt, invoice or bill"),
        CLIPSceneTag(id: "macro",         label: "微距",    clipPrompt: "a macro close-up photo"),
        CLIPSceneTag(id: "portrait",      label: "人像",    clipPrompt: "a portrait photo of a person's face"),
        CLIPSceneTag(id: "black-white",   label: "黑白",    clipPrompt: "a black and white photo"),

        // --- 季节/节日类 ---
        CLIPSceneTag(id: "spring",        label: "春天",    clipPrompt: "a photo of a spring scene with blossoms"),
        CLIPSceneTag(id: "summer",        label: "夏天",    clipPrompt: "a photo of a summer scene"),
        CLIPSceneTag(id: "autumn",        label: "秋天",    clipPrompt: "a photo of an autumn scene with fall colors"),
        CLIPSceneTag(id: "winter",        label: "冬天",    clipPrompt: "a photo of a winter scene"),
        CLIPSceneTag(id: "holiday",       label: "节日",    clipPrompt: "a photo of a holiday celebration like Christmas or New Year"),
        CLIPSceneTag(id: "birthday",      label: "生日",    clipPrompt: "a photo of a birthday party with a cake"),
    ]

    /// 按 id 索引快速查找。
    static let byID: [String: CLIPSceneTag] = {
        var d: [String: CLIPSceneTag] = [:]
        for t in all { d[t.id] = t }
        return d
    }()
}
