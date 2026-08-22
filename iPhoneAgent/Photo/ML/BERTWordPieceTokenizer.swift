// BERTWordPieceTokenizer.swift
// 中文 BERT WordPiece 分词器（chinese-roberta-wwm-ext 词表，21128 tokens）。
//
// Chinese-CLIP 文本塔的输入是 BERT 风格 token ids：
//   [CLS] + tokens(截断到 max-2) + [SEP] + [PAD]...，attention_mask 标记非 PAD 位置。
// 分词流程与 BERT BasicTokenizer + WordPiece 完全一致：
//   1) 清理控制字符、空白归一
//   2) 小写化（CJK 不受影响）
//   3) CJK 字符逐字切分（中文按字拆分），标点独立成 token，拉丁字母/数字连续段成词
//   4) WordPiece 贪心最长匹配（"##" 前缀表示续接片段），未收录词输出 [UNK]
//
// 词表来源：OFA-Sys/chinese-clip-vit-base-patch16 的 vocab.txt
// （Bundle 资源 CLIPVocab/chinese_bert_vocab.txt）。

import Foundation

/// BERT WordPiece 分词器（中文）。
final class BERTWordPieceTokenizer {

    /// 编码产出：token ids 与 attention mask（等长）。
    struct Encoded {
        let inputIds: [Int32]
        let attentionMask: [Int32]
    }

    private let vocab: [String: Int32]
    private let unkID: Int32
    private let clsID: Int32
    private let sepID: Int32
    private let padID: Int32

    /// 单个词的最大字符数（超过直接 [UNK]，与 BERT 实现一致）。
    private let maxWordChars = 100

    /// - Parameter vocabText: vocab.txt 全文（每行一个 token，行号 = id）。
    init?(vocabText: String) {
        var dict: [String: Int32] = [:]
        // 注意：必须严格按 "\n" 切分（与 Python readlines 一致）。
        // String.enumerateLines 会把词表里的 U+2028/U+2029 等分隔符类 token
        // 当作额外换行，导致行号整体偏移，输出 ids 全错。
        let rawLines = vocabText.components(separatedBy: "\n")
        for (i, raw) in rawLines.enumerated() {
            let token = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
            if dict[token] == nil {
                dict[token] = Int32(i)
            }
        }
        guard let unk = dict["[UNK]"],
              let cls = dict["[CLS]"],
              let sep = dict["[SEP]"],
              let pad = dict["[PAD]"] else { return nil }
        self.vocab = dict
        self.unkID = unk
        self.clsID = cls
        self.sepID = sep
        self.padID = pad
    }

    /// 从 Bundle 加载 chinese_bert_vocab.txt；缺失返回 nil。
    static func fromBundle() -> BERTWordPieceTokenizer? {
        guard let url = Bundle.main.url(forResource: "chinese_bert_vocab", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return BERTWordPieceTokenizer(vocabText: text)
    }

    /// 把文本编码为定长序列：[CLS] + tokens + [SEP] + [PAD]...，返回 ids 与 attention mask。
    /// - Parameters:
    ///   - text: 任意文本（中文/英文混合均可）。
    ///   - maxLength: 序列总长（Chinese-CLIP 文本塔 = 52）。
    func encode(_ text: String, maxLength: Int) -> Encoded {
        let wordPieces = tokenize(text)
        // 预留 [CLS]/[SEP] 两个位置。
        let contentBudget = max(maxLength - 2, 0)
        let truncated = Array(wordPieces.prefix(contentBudget))

        var ids: [Int32] = [clsID]
        ids.append(contentsOf: truncated.map { vocab[$0] ?? unkID })
        ids.append(sepID)

        var mask: [Int32] = Array(repeating: 1, count: ids.count)
        let padCount = maxLength - ids.count
        if padCount > 0 {
            ids.append(contentsOf: Array(repeating: padID, count: padCount))
            mask.append(contentsOf: Array(repeating: 0, count: padCount))
        }
        return Encoded(inputIds: ids, attentionMask: mask)
    }

    // MARK: - BasicTokenizer（清理 + 切词）

    /// 文本 → WordPiece token 序列。
    func tokenize(_ text: String) -> [String] {
        basicTokenize(text).flatMap { wordPiece(token: $0) }
    }

    /// BasicTokenizer：清理控制字符、小写化、CJK 逐字、标点独立、空白分词。
    private func basicTokenize(_ text: String) -> [String] {
        // 1) 清理：控制字符丢弃，各类空白统一为空格。
        var cleaned = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if isWhitespace(scalar) {
                cleaned.append(" ")
            } else if !isControl(scalar) {
                cleaned.append(scalar)
            }
        }
        // 2) 小写化（对 CJK 无影响）。
        let lowered = String(cleaned).lowercased()

        // 3) 逐字符分词：CJK 与标点独立成 token，其余连续段成词。
        var tokens: [String] = []
        var current = String.UnicodeScalarView()
        func flush() {
            if !current.isEmpty {
                tokens.append(String(current))
                current = String.UnicodeScalarView()
            }
        }
        for scalar in lowered.unicodeScalars {
            if scalar == " " {
                flush()
            } else if isCJK(scalar) {
                flush()
                tokens.append(String(Character(scalar)))
            } else if isPunctuation(scalar) {
                flush()
                tokens.append(String(Character(scalar)))
            } else {
                current.append(scalar)
            }
        }
        flush()
        return tokens
    }

    /// WordPiece：贪心最长匹配，续接片段用 "##" 前缀；任一子串无法匹配则整词 [UNK]。
    private func wordPiece(token: String) -> [String] {
        guard !token.isEmpty else { return [] }
        let chars = Array(token.unicodeScalars)
        guard chars.count <= maxWordChars else { return ["[UNK]"] }

        var pieces: [String] = []
        var start = 0
        while start < chars.count {
            var end = chars.count
            var matched: String?
            while start < end {
                var sub = String(String.UnicodeScalarView(chars[start..<end]))
                if start > 0 { sub = "##" + sub }
                if vocab[sub] != nil {
                    matched = sub
                    break
                }
                end -= 1
            }
            guard let piece = matched else { return ["[UNK]"] }
            pieces.append(piece)
            start = end
        }
        return pieces
    }

    // MARK: - 字符类别判定（与 BERT 官方实现一致）

    private func isWhitespace(_ scalar: Unicode.Scalar) -> Bool {
        if scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r" { return true }
        // Unicode Zs 类别。
        switch scalar.value {
        case 0x00A0, 0x1680, 0x2000...0x200A, 0x202F, 0x205F, 0x3000:
            return true
        default:
            return false
        }
    }

    private func isControl(_ scalar: Unicode.Scalar) -> Bool {
        if scalar == "\t" || scalar == "\n" || scalar == "\r" { return false }
        switch scalar.value {
        case 0x00...0x1F, 0x7F...0x9F:
            return true
        // Cf 类别（零宽字符等）。
        case 0x00AD, 0x200B...0x200F, 0x2028, 0x2029, 0x2060...0x206F, 0xFEFF:
            return true
        default:
            return false
        }
    }

    private func isPunctuation(_ scalar: Unicode.Scalar) -> Bool {
        // ASCII 标点段。
        switch scalar.value {
        case 33...47, 58...64, 91...96, 123...126:
            return true
        default:
            break
        }
        // Unicode 标点类别（含全角标点 ，。！？等）。
        switch scalar.value {
        case 0x2010...0x2027,  // 通用标点
             0x2030...0x205E,
             0x3001...0x3003,  // 、。〃
             0x3008...0x3011,  // 各类括号引号
             0x3014...0x301F,
             0xFF01...0xFF0F,  // 全角 ！＂＃＄％＆＇（）＊＋，－．／
             0xFF1A...0xFF20,  // ：；＜＝＞？＠
             0xFF3B...0xFF40,  // ［＼］＾＿｀
             0xFF5B...0xFF65:  // ｛｜｝～等
            return true
        default:
            return false
        }
    }

    private func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x4E00...0x9FFF,    // CJK 统一表意
             0x3400...0x4DBF,    // 扩展 A
             0x20000...0x2A6DF,  // 扩展 B
             0x2A700...0x2B73F,  // 扩展 C/D
             0x2B740...0x2B81F,
             0x2B820...0x2CEAF,
             0xF900...0xFAFF,    // 兼容表意
             0x2F800...0x2FA1F,
             0x3005, 0x3007,     // 々 〇
             0x3021...0x3029,    // 苏州码子
             0x3038...0x303F:    // 〸〹〺等
            return true
        default:
            return false
        }
    }
}
