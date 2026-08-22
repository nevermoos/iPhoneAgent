// CLIPQueryTranslator.swift
// 中文查询 → 英文 CLIP prompt 的词典桥接。
//
// 为什么需要：MobileCLIP 是英文 CLIP，text encoder 的 BPE 词表（clip_vocab.json）
// 只覆盖英文——中文文本会被拆成字节级垃圾 token，embedding 完全无语义，
// 直接编码中文查询会导致语义搜索结果完全随机（这是「搜出来的完全不对」的根因）。
//
// 桥接策略：内置「中文关键词 → 英文 CLIP prompt」双语词典（与 60 个场景标签体系
// 对齐并扩展常见同义词，如 晚霞/黄昏/夕阳/落日 → sunset）。用户中文查询经词典
// 匹配后转成英文 prompt 再编码，英文 CLIP 对英文 prompt 的零样本效果本身很好。
//
// 英文查询不经词典直接编码（CLIP 原生支持）。

import Foundation

enum CLIPQueryTranslator {

    /// 翻译结果。
    struct Translation {
        /// 编码用的英文 prompt 列表（多命中时多路融合，每张照片取最高分）。
        let prompts: [String]
        /// 命中的中文标签（供 UI 展示「已理解为 …」）。
        let matchedLabels: [String]
        /// 查询是否含中文（决定走词典还是直编码）。
        let isChineseQuery: Bool
    }

    // MARK: - 词典

    /// 中文关键词 → (展示标签, 英文 CLIP prompt)。
    /// 同义词合并到同一 prompt；关键词长度降序匹配（「生日蛋糕」优先于「蛋糕」）。
    private static let dictionary: [(keywords: [String], label: String, prompt: String)] = [
        // 人物
        (["自拍", "自拍头像"], "自拍", "a selfie photo"),
        (["合影", "合照", "合影留念", "集体照", "多人", "合照"], "合影", "a group photo of people together"),
        (["人物", "有人", "人像", "肖像", "证件照", "证件照", "身份证", "头像", "正脸照"], "人物", "a portrait photo of a person"),
        (["小孩", "孩子", "儿童", "宝宝", "婴儿", "萌娃"], "儿童", "a photo of a child or baby"),
        // 宠物
        (["猫", "猫咪", "小猫", "喵"], "猫", "a photo of a cat"),
        (["狗", "狗狗", "小狗", "汪", "柴犬", "金毛"], "狗", "a photo of a dog"),
        (["宠物", "萌宠"], "宠物", "a photo of a pet, cat or dog"),
        // 风景/自然
        (["晚霞", "黄昏", "夕阳", "落日", "日落", "火烧云", "余晖"], "日落", "a photo of a sunset"),
        (["日出", "黎明", "清晨的太阳", "晨曦"], "日出", "a photo of a sunrise"),
        (["风景", "山水", "自然风光", "风光", "景色"], "风景", "a landscape photo of nature scenery"),
        (["山", "山脉", "群山", "高山", "雪山"], "山脉", "a photo of mountains"),
        (["海", "大海", "海边", "海洋", "海边", "海景"], "海洋", "a photo of the ocean or sea"),
        (["森林", "树林", "树林", "树木"], "森林", "a photo of a forest with trees"),
        (["天空", "蓝天", "白云", "云"], "天空", "a photo of the sky"),
        (["花", "花朵", "鲜花", "花卉", "樱花", "郁金香"], "花卉", "a close-up photo of flowers"),
        (["沙滩", "海滩", "海滨", "海边沙滩"], "海滩", "a photo of a beach"),
        (["雪", "下雪", "雪景", "雪地", "雪天"], "雪景", "a photo of snow or a snowy scene"),
        (["雨", "雨天", "下雨", "雨滴", "雨伞"], "雨天", "a photo of rain or a rainy day"),
        (["烟花", "焰火", "烟花秀"], "烟花", "a photo of fireworks in the sky"),
        // 时间/光照
        (["黄金时刻", "金色阳光", "暖光"], "黄金时刻", "a photo taken during golden hour with warm light"),
        (["白天", "日光", "日间"], "白天", "a photo taken during the day"),
        (["室内", "屋内", "房间里"], "室内", "a photo taken indoors"),
        (["户外", "室外", "野外"], "户外", "a photo taken outdoors"),
        (["夜景", "夜晚", "晚上", "夜里", "夜间"], "夜景", "a night photo taken in the dark"),
        // 活动/场景
        (["旅行", "旅游", "出游", "度假", "景点", "游客"], "旅行", "a travel photo of a tourist destination"),
        (["城市", "都市", "街景", "高楼", "天际线", "城市夜景"], "城市", "a photo of a city street or skyline"),
        (["建筑", "建筑物", "老房子", "教堂", "寺庙"], "建筑", "a photo of a building or architecture"),
        (["婚礼", "结婚", "婚纱", "新娘"], "婚礼", "a wedding photo"),
        (["聚会", "派对", "聚餐", "庆祝", "团建"], "聚会", "a photo of a party or celebration"),
        (["毕业", "毕业照", "毕业典礼", "学位服"], "毕业", "a graduation photo"),
        (["运动", "打球", "踢球", "比赛", "运动", "跑步"], "运动", "a photo of people playing sports"),
        (["演唱会", "音乐会", "live", "演出"], "演唱会", "a photo of a concert or live music event"),
        (["健身", "健身房", "撸铁", "锻炼", "瑜伽"], "健身", "a photo of people working out in a gym"),
        (["徒步", "登山", "爬山", "远足"], "徒步", "a photo of hiking or trekking on a trail"),
        (["露营", "帐篷", "野营"], "露营", "a photo of camping outdoors with a tent"),
        (["展览", "博物馆", "美术馆", "艺术展"], "展览", "a photo taken in a museum or art exhibition"),
        (["酒店", "旅馆", "民宿", "房间"], "酒店", "a photo of a hotel room"),
        (["机场", "车站", "火车站", "高铁", "飞机"], "机场车站", "a photo of an airport or train station"),
        // 物品
        (["美食", "食物", "吃的", "菜肴", "大餐", "火锅", "烧烤", "餐厅", "做饭"], "美食", "a photo of food or a meal"),
        (["咖啡", "咖啡杯", "拿铁", "咖啡馆"], "咖啡", "a photo of a cup of coffee"),
        (["饮品", "饮料", "奶茶", "果汁", "酒"], "饮品", "a photo of a beverage or drink"),
        (["汽车", "车", "轿车", "开车", "公路"], "汽车", "a photo of a car"),
        (["书", "书籍", "看书", "读书"], "书籍", "a photo of books"),
        (["艺术品", "画作", "油画", "画"], "艺术品", "a photo of a painting or artwork"),
        (["穿搭", "衣服", "服装", "鞋子", "购物车", "买衣服"], "穿搭", "a photo of clothing, shoes or fashion outfit"),
        // 拍照类型/屏幕
        (["截图", "截屏", "屏幕截图", "录屏"], "截图", "a screenshot of a phone or app screen"),
        (["聊天记录", "聊天", "对话截图", "微信聊天"], "聊天记录", "a screenshot of a chat conversation with message bubbles"),
        (["表情包", "梗图", "表情", "斗图"], "表情包", "a funny meme image or sticker"),
        (["文档", "文件", "资料", "试卷", "笔记"], "文档", "a photo of a document or paper"),
        (["小票", "发票", "收据", "账单", "收银条"], "小票", "a photo of a receipt, invoice or bill"),
        (["微距", "特写", "近拍"], "微距", "a macro close-up photo"),
        (["黑白", "黑白照", "单色"], "黑白", "a black and white photo"),
        // 季节/节日
        (["春天", "春景", "花开的季节", "春天"], "春天", "a photo of a spring scene with blossoms"),
        (["夏天", "夏景", "夏日"], "夏天", "a photo of a summer scene"),
        (["秋天", "秋景", "秋叶", "枫叶", "金秋"], "秋天", "a photo of an autumn scene with fall colors"),
        (["冬天", "冬景", "冬日"], "冬天", "a photo of a winter scene"),
        (["节日", "过年", "春节", "圣诞节", "新年", "圣诞"], "节日", "a photo of a holiday celebration like Christmas or New Year"),
        (["生日", "生日蛋糕", "蛋糕", "庆生"], "生日", "a photo of a birthday party with a cake"),
    ]

    /// 关键词按长度降序（长词优先匹配，避免「生日蛋糕」被「蛋糕」抢先）。
    private static let sortedEntries: [(keyword: String, label: String, prompt: String)] = {
        var entries: [(String, String, String)] = []
        for entry in dictionary {
            for kw in entry.keywords {
                entries.append((kw, entry.label, entry.prompt))
            }
        }
        entries.sort { $0.0.count > $1.0.count }
        return entries.map { (keyword: $0.0, label: $0.1, prompt: $0.2) }
    }()

    // MARK: - 翻译

    /// 翻译用户查询为英文 CLIP prompt 列表。
    /// - Parameter query: 用户输入（中文或英文）。
    /// - Returns: prompts 为空表示中文查询没有命中词典（调用方提示换关键词）。
    static func translate(_ query: String) -> Translation {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let isChinese = trimmed.unicodeScalars.contains { $0.properties.isIdeographic || ($0.value >= 0x4E00 && $0.value <= 0x9FFF) }

        // 英文查询：直接用（包一层 CLIP 友好前缀提高零样本精度）。
        guard isChinese else {
            let lower = trimmed.lowercased()
            let prompt = lower.hasPrefix("a photo") ? trimmed : "a photo of \(trimmed)"
            return Translation(prompts: [prompt], matchedLabels: [], isChineseQuery: false)
        }

        // 中文查询：词典匹配（长词优先，命中即收集，跳过已消费字符）。
        var prompts: [String] = []
        var labels: [String] = []
        var consumed = Set<String>()  // 已命中的关键词（去重）
        for entry in sortedEntries {
            guard !consumed.contains(entry.keyword),
                  trimmed.contains(entry.keyword) else { continue }
            consumed.insert(entry.keyword)
            if !labels.contains(entry.label) {
                labels.append(entry.label)
            }
            if !prompts.contains(entry.prompt) {
                prompts.append(entry.prompt)
            }
            // 最多融合 3 路 prompt（太多反而稀释信号）。
            if prompts.count >= 3 { break }
        }

        return Translation(prompts: prompts, matchedLabels: labels, isChineseQuery: true)
    }
}
