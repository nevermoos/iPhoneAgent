import Foundation

/// 微信截图版式解析器。
///
/// 当前实现「好友主页」固定版式解析（`ScreenshotKind.friendProfile`）。
/// 朋友圈 / 聊天截图已通过 `ScreenshotKind` 枚举预留扩展点，MVP 不实现。
struct WeChatScreenshotParser {

    /// 支持的截图类型。
    enum ScreenshotKind {
        /// 微信好友主页截图（MVP 支持）。
        case friendProfile
        // case moments  // 预留：朋友圈截图
        // case chat     // 预留：聊天截图
    }

    /// 依据版式解析截图文本。
    /// - Parameters:
    ///   - lines: OCR 识别出的文本行（保留原始顺序）。
    ///   - kind: 截图类型，默认好友主页。
    static func parse(_ lines: [RecognizedTextLine],
                      kind: ScreenshotKind = .friendProfile) -> WeChatProfileDraft {
        switch kind {
        case .friendProfile:
            return parseFriendProfile(lines)
        }
    }

    // MARK: - 好友主页解析

    /// 解析好友主页：提取昵称 / 备注 / 地区 / 签名。
    ///
    /// 解析策略（启发式，符合微信好友资料页常见版式）：
    /// - 地区：包含「地区」关键字的行，取冒号后内容。
    /// - 签名：包含「签名 / 个性签名」关键字的行，取冒号后内容。
    /// - 备注：包含「备注」关键字的行，取冒号后内容。
    /// - 昵称：首个「不含冒号且非菜单项」的文本行（通常为顶部大字号昵称）。
    private static func parseFriendProfile(_ lines: [RecognizedTextLine]) -> WeChatProfileDraft {
        let texts = lines.map { $0.text }

        let menuKeywords = ["备注和标签", "朋友权限", "微信号", "设置备注", "更多信息",
                            "发消息", "音视频通话", "标签", "朋友圈"]

        var region: String?
        var signature: String?
        var remark: String?
        var nickname: String?

        for raw in texts {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }

            if let value = line.relateoValue(afterPrefixes: ["地区：", "地区:", "地区"]) {
                region = value.nonEmpty
                continue
            }
            if let value = line.relateoValue(afterPrefixes: ["签名：", "签名:", "个性签名：", "个性签名:"]) {
                signature = value.nonEmpty
                continue
            }
            if let value = line.relateoValue(afterPrefixes: ["备注：", "备注:", "备注名：", "备注名:"]) {
                remark = value.nonEmpty
                continue
            }
        }

        // 昵称启发式：取首个不含冒号、且非菜单项的文本行。
        for raw in texts {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.contains("：") || line.contains(":") { continue }
            if menuKeywords.contains(where: { line.contains($0) }) { continue }
            if nickname == nil {
                nickname = line.nonEmpty
            }
        }

        return WeChatProfileDraft(nickname: nickname, remark: remark, region: region, signature: signature)
    }
}

private extension String {
    /// 若以给定前缀之一开头，返回去除前缀并去空白后的剩余内容。
    func relateoValue(afterPrefixes prefixes: [String]) -> String? {
        for prefix in prefixes where self.hasPrefix(prefix) {
            return String(self.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }
}
