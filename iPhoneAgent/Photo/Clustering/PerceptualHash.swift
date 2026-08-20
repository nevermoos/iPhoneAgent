// PerceptualHash.swift
// 基于 DCT 的感知哈希（64-bit），用于相似/重复照片检测。
// 同一张图（含轻微压缩/缩放/调色）的哈希汉明距离很小；不同图距离大。

import UIKit

struct PerceptualHash {

    /// 哈希长度（bit）。
    static let hashSize = 64

    /// 下采样尺寸（正方形）。
    private static let downscale = 32

    /// 对图片计算 64-bit 感知哈希，返回 64 字符的 "0/1" 字符串。
    func compute(_ image: UIImage) -> String {
        guard let matrix = Self.grayscaleMatrix(image) else {
            return String(repeating: "0", count: Self.hashSize)
        }
        let dct = Self.dct2d(matrix)
        // 取左上 8x8 共 64 个低频系数（含 DC 项），与 hashSize 一致。
        var coeffs: [Float] = []
        for r in 0..<8 {
            for c in 0..<8 {
                coeffs.append(dct[r][c])
            }
        }
        guard coeffs.count == Self.hashSize else {
            return String(repeating: "0", count: Self.hashSize)
        }
        let median = Self.median(coeffs)
        var bits = ""
        for v in coeffs {
            bits.append(v > median ? "1" : "0")
        }
        return bits
    }

    /// 两个哈希的汉明距离（不同 bit 数）。
    func hamming(_ a: String, _ b: String) -> Int {
        guard a.count == b.count else { return Int.max }
        var diff = 0
        for (ca, cb) in zip(a, b) where ca != cb { diff += 1 }
        return diff
    }

    // MARK: - 内部

    /// 将图片下采样为 32x32 灰度矩阵（值 0..1）。
    private static func grayscaleMatrix(_ image: UIImage) -> [[Float]]? {
        let size = downscale
        // 直接使用源 cgImage（真实照片一定有），用 CGContext 缩放到 32x32 并读取像素。
        guard let cg = image.cgImage else { return nil }
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        guard let ctx = CGContext(data: &pixels, width: size, height: size, bitsPerComponent: 8,
                                  bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: size, height: size))
        var matrix = [[Float]](repeating: [Float](repeating: 0, count: size), count: size)
        for y in 0..<size {
            for x in 0..<size {
                let i = (y * size + x) * 4
                let r = Float(pixels[i]) / 255.0
                let g = Float(pixels[i + 1]) / 255.0
                let b = Float(pixels[i + 2]) / 255.0
                matrix[y][x] = 0.299 * r + 0.587 * g + 0.114 * b
            }
        }
        return matrix
    }

    /// 2D DCT-II（行列分别做 1D DCT）。
    private static func dct2d(_ input: [[Float]]) -> [[Float]] {
        let rows = input.map { dct1d($0) }
        let transposed = transpose(rows)
        let cols = transposed.map { dct1d($0) }
        return transpose(cols)
    }

    private static func dct1d(_ x: [Float]) -> [Float] {
        let n = x.count
        var out = [Float](repeating: 0, count: n)
        for k in 0..<n {
            var sum: Float = 0
            for m in 0..<n {
                sum += x[m] * cos(Float.pi * Float(k) * (Float(m) + 0.5) / Float(n))
            }
            out[k] = (k == 0) ? sum * 0.5 : sum
        }
        return out
    }

    private static func transpose(_ m: [[Float]]) -> [[Float]] {
        guard let first = m.first else { return m }
        let rows = m.count, cols = first.count
        var result = [[Float]](repeating: [Float](repeating: 0, count: rows), count: cols)
        for r in 0..<rows {
            for c in 0..<cols {
                result[c][r] = m[r][c]
            }
        }
        return result
    }

    private static func median(_ values: [Float]) -> Float {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let mid = sorted.count / 2
        if sorted.count % 2 == 1 {
            return sorted[mid]
        }
        return (sorted[mid - 1] + sorted[mid]) / 2
    }
}
