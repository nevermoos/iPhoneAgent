// CLIPTokenizer.swift
// CLIP BPE Tokenizer（byte-level，与 OpenAI CLIP / open_clip 一致）。
//
// MobileCLIP 的 CoreML text 模型输入是 [1, 77] Int32 token ids，
// 与标准 CLIP tokenizer 编码方式完全一致：
//   - byte-level BPE（GPT-2 风格的 bytes_to_unicode 映射）
//   - context_length = 77
//   - SOS/BOS = 49406, EOS = 49407, PAD = 0
//   - 编码序列：[SOS] + bpe_tokens + [EOS]，pad/truncate 到 77
//   - 文本做 NFC normalize + lowercase（CLIP 标准预处理）

import Foundation
import CoreML

/// CLIP BPE Tokenizer，用于 MobileCLIP text 模型输入。
final class CLIPTokenizer {

    /// CLIP context length（text 模型输入第二维）。
    static let contextLength = 77

    /// 特殊 token id（与 open_clip CLIP Tokenizer 一致）。
    static let sosToken = 49406   // start of sequence
    static let eosToken = 49407   // end of sequence
    static let padToken = 0       // padding

    /// BPE 词表：token 字符串 → id。
    private let encoder: [String: Int]
    /// BPE 合并规则：按优先级排序的 byte 对。
    private let bpeRanks: [[String]: Int]
    /// 字节 → unicode 字符映射（GPT-2 bytes_to_unicode）。
    private let byteEncoder: [UInt8: String]
    /// 反向映射（unicode 字符 → 字节），用于编码。
    private let textToBytes: [String: UInt8]

    /// 正则分词模式（CLIP 标准）。
    private let pattern: NSRegularExpression

    /// 懒加载单例（首次使用时从 Bundle 加载词表）。
    static let shared: CLIPTokenizer? = CLIPTokenizer()

    /// 从 Bundle 加载词表初始化；词表缺失时返回 nil。
    private init?() {
        guard let vocabURL = Bundle.main.url(forResource: "clip_vocab", withExtension: "json"),
              let mergesURL = Bundle.main.url(forResource: "clip_merges", withExtension: "txt"),
              let vocabData = try? Data(contentsOf: vocabURL),
              let vocab = try? JSONSerialization.jsonObject(with: vocabData) as? [String: Int] else {
            return nil
        }

        // merges.txt：首行是版本头（#version: 0.2），后续每行是一对空格分隔的 token。
        guard let mergesText = try? String(contentsOf: mergesURL, encoding: .utf8) else {
            return nil
        }
        let mergesLines = mergesText
            .components(separatedBy: "\n")
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        var ranks: [[String]: Int] = [:]
        for (i, line) in mergesLines.enumerated() {
            let parts = line.components(separatedBy: " ")
            guard parts.count == 2 else { continue }
            ranks[parts] = i
        }

        // bytes_to_unicode：把 0-255 字节映射到可打印 unicode 字符。
        let byteMap = Self.bytesToUnicode()
        var be = [UInt8: String]()
        var tb = [String: UInt8]()
        for (byte, char) in byteMap {
            be[byte] = char
            tb[char] = byte
        }

        // CLIP 标准正则分词（与 OpenAI CLIP 一致）。
        guard let pat = try? NSRegularExpression(
            pattern: #"<\|startoftext\|>|<\|endoftext\|>|'s|'t|'re|'ve|'m|'ll|'d| ?[\p{L}]+| ?[\p{N}]+| ?[^\s\p{L}\p{N}]+|\s+(?!\S)|\s+"#,
            options: [.caseInsensitive]
        ) else {
            return nil
        }

        self.encoder = vocab
        self.bpeRanks = ranks
        self.byteEncoder = be
        self.textToBytes = tb
        self.pattern = pat
    }

    // MARK: - 编码

    /// 把文本编码为 [1, 77] Int32 token ids（SOS + BPE + EOS，pad 到 77）。
    /// - Parameter text: 待编码文本。
    /// - Returns: MLMultiArray shape [1, 77] Int32；编码失败返回 nil。
    func encode(_ text: String) -> MLMultiArray? {
        let tokens = tokenize(text)
        return buildMultiArray(tokens)
    }

    /// 把文本编码为 token id 数组（含 SOS + EOS，未 pad）。
    func encodeToIds(_ text: String) -> [Int] {
        let tokens = tokenize(text)
        return [Self.sosToken] + tokens + [Self.eosToken]
    }

    // MARK: - 内部

    /// 文本 → BPE token id 数组（不含特殊 token）。
    private func tokenize(_ text: String) -> [Int] {
        // CLIP 标准预处理：NFC normalize + lowercase。
        let normalized = (text as NSString).precomposedStringWithCompatibilityMapping.lowercased()

        // 正则分词。
        let range = NSRange(normalized.startIndex..., in: normalized)
        let matches = pattern.matches(in: normalized, range: range)

        var bpeTokens: [Int] = []
        for m in matches {
            guard let mr = Range(m.range, in: normalized) else { continue }
            let piece = String(normalized[mr])
            // 每个 piece → 字节级 unicode token → BPE 合并 → id。
            let token = byteEncode(piece)
            let bpeWords = bpe(token)
            for w in bpeWords {
                // 用 byte-encoded 形式查词表。
                if let id = encoder[w] {
                    bpeTokens.append(id)
                }
            }
        }
        return bpeTokens
    }

    /// 把字符串逐字符映射到字节级 unicode token（bytes_to_unicode 的逆映射 + 查找）。
    private func byteEncode(_ piece: String) -> String {
        // 先把 piece 编码为 UTF-8 字节，再逐字节用 byteEncoder 映射到 unicode 字符。
        let bytes = Array(piece.utf8)
        return bytes.compactMap { byteEncoder[$0] }.joined()
    }

    /// BPE 合并：把字节级 unicode token 字符串按合并规则切分成子词。
    private func bpe(_ token: String) -> [String] {
        guard !token.isEmpty else { return [] }
        var word = token.map { String($0) }
        var pairs = getPairs(word)
        while !pairs.isEmpty {
            // 找 rank 最小的 pair。
            guard let minPair = pairs.min(by: { (a, b) -> Bool in
                (bpeRanks[a] ?? .max) > (bpeRanks[b] ?? .max)
            }), let rank = bpeRanks[minPair], rank >= 0 else {
                break
            }
            // 合并所有出现的 minPair。
            let first = minPair[0]
            let second = minPair[1]
            var newWord: [String] = []
            var i = 0
            while i < word.count {
                if i < word.count - 1, word[i] == first, word[i + 1] == second {
                    newWord.append(first + second)
                    i += 2
                } else {
                    newWord.append(word[i])
                    i += 1
                }
            }
            word = newWord
            if word.count == 1 { break }
            pairs = getPairs(word)
        }
        return word
    }

    /// 取相邻字符对。
    private func getPairs(_ word: [String]) -> [[String]] {
        var pairs: [[String]] = []
        for i in 0..<(word.count - 1) {
            pairs.append([word[i], word[i + 1]])
        }
        return pairs
    }

    /// 构造 [1, 77] Int32 MLMultiArray（SOS + tokens + EOS，pad 到 77）。
    private func buildMultiArray(_ tokens: [Int]) -> MLMultiArray? {
        let seq = [Self.sosToken] + tokens + [Self.eosToken]
        let maxLen = Self.contextLength
        // 截断：保留 SOS + 前 (75) 个 token + EOS。
        var padded: [Int32]
        if seq.count >= maxLen {
            padded = [Int32](seq.prefix(maxLen - 1)) + [Int32(Self.eosToken)]
        } else {
            padded = seq.map { Int32($0) } + [Int32](repeating: Int32(Self.padToken), count: maxLen - seq.count)
        }
        guard let arr = try? MLMultiArray(shape: [1, NSNumber(value: maxLen)], dataType: .int32) else {
            return nil
        }
        let ptr = arr.dataPointer.bindMemory(to: Int32.self, capacity: maxLen)
        for i in 0..<maxLen {
            ptr[i] = padded[i]
        }
        return arr
    }

    // MARK: - bytes_to_unicode（GPT-2 风格）

    /// GPT-2 的 bytes_to_unicode：把 0-255 字节映射到可打印 unicode 字符。
    /// 可打印 ASCII（33-126）、Latin-1 补充（161-172、174-255）直接映射为自身字符；
    /// 其余字节（0-32, 127-160, 173）映射到 U+0100 起始的连续 unicode 字符。
    private static func bytesToUnicode() -> [(UInt8, String)] {
        // 可直接映射的字符码点范围。
        let bs: [UInt8] = Array(0...255)
        // 可直接用 chr() 的字节集合。
        let printable: Set<UInt8> = {
            var s = Set<UInt8>()
            // 可打印 ASCII：!"#$...~（33-126）
            s.formUnion(Array(33...126))
            // Latin-1 补充可打印：161-172, 174-255（跳过 173=soft hyphen）
            s.formUnion(Array(161...172))
            s.formUnion(Array(174...255))
            return s
        }()

        var result: [(UInt8, String)] = []
        var n: UInt32 = 0
        for b in bs {
            if printable.contains(b) {
                if let scalar = Unicode.Scalar(b) {
                    result.append((b, String(scalar)))
                } else {
                    result.append((b, String(Unicode.Scalar(n)!)))
                    n += 1
                }
            } else {
                result.append((b, String(Unicode.Scalar(256 + n)!)))
                n += 1
            }
        }
        return result
    }
}
