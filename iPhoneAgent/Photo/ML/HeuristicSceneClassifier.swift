// HeuristicSceneClassifier.swift
// 无模型兜底场景分类器（Heuristic Scene Classifier）。
//
// 当工程未打包真实 CoreML 场景模型（即 MLModelProvider 走回退路径）时，本类不依赖任何
// 机器学习模型，而是基于「纯图像统计 + Vision 内置人脸检测（VNDetectFaceRectanglesRequest，
// 无需模型）」产出场景/物体标签，保证「无 CoreML 模型也可离线产出场景标签」。
//
// 一旦 Bundle 内存在可用的 CoreML 场景模型，MLModelProvider 会优先实例化
// CoreMLSceneClassifier 接管，本类不会被使用。

import Vision
import UIKit

/// 基于图像统计 + Vision 人脸检测的无模型场景分类器。
struct HeuristicSceneClassifier: SceneClassifier {

    /// 始终可用（纯本地计算，无模型依赖）。
    let isAvailable: Bool = true

    /// 复用 Vision 人脸检测请求，避免逐张照片重复创建。
    private let faceRequest = VNDetectFaceRectanglesRequest()

    // MARK: - SceneClassifier

    func classify(_ image: UIImage) async throws -> [PhotoSceneClassification] {
        // 无 CGImage（如方向信息缺失）时无法分析，直接返回空。
        guard let cgImage = image.cgImage else { return [] }

        // 1) 人脸检测（Vision 内置，离线可用）。若推理上下文不可用（如部分环境/资源受限），
        //    退化为「无人脸」并继续基于图像统计产出场景标签，避免整张图场景分析失败。
        let faceCount: Int
        do {
            faceCount = try await detectFaceCount(cgImage)
        } catch {
            faceCount = 0
        }

        // 2) 渲染为统一的 32-bit RGBA 像素缓冲（自带兜底，避免原图位深/通道布局差异导致越界）。
        guard let buffer = Self.renderRGBA(cgImage) else { return [] }

        // 3) 统计图像特征并生成标签。
        let stats = Self.computeStats(pixels: buffer.pixels, width: buffer.width, height: buffer.height)
        return Self.buildLabels(faceCount: faceCount, stats: stats)
    }

    // MARK: - 人脸检测（Vision 内置，无需模型）

    /// 检测图中人脸数量。
    /// - Parameter cgImage: 待检测图像。
    /// - Returns: 人脸数量。
    private func detectFaceCount(_ cgImage: CGImage) async throws -> Int {
        try await withCheckedThrowingContinuation { continuation in
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([faceRequest])
                continuation.resume(returning: faceRequest.results?.count ?? 0)
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    // MARK: - 像素读取（统一兜底为 32-bit RGBA）

    /// 将图像缩放到 maxSize 以内并渲染为 32-bit RGBA（premultipliedLast）像素缓冲。
    ///
    /// 通过 `CGContext` 统一输出布局，无需直接读取 `dataProvider` 字节，
    /// 从而兼容任意 `bitsPerPixel` / 通道顺序（RGBA、BGRA 等），杜绝索引越界。
    /// - Parameters:
    ///   - cgImage: 源图像。
    ///   - maxSize: 长边上限（像素），用于兼顾性能与统计代表性。
    /// - Returns: 像素缓冲及其尺寸；无法渲染时返回 nil。
    private static func renderRGBA(_ cgImage: CGImage, maxSize: Int = 400) -> (pixels: [UInt8], width: Int, height: Int)? {
        let w = cgImage.width
        let h = cgImage.height
        guard w > 0, h > 0 else { return nil }

        let scale = min(1.0, Double(maxSize) / Double(max(w, h)))
        let dw = max(1, Int(Double(w) * scale))
        let dh = max(1, Int(Double(h) * scale))

        var pixels = [UInt8](repeating: 0, count: dw * dh * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: dw,
            height: dh,
            bitsPerComponent: 8,
            bytesPerRow: dw * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: dw, height: dh))
        return (pixels, dw, dh)
    }

    // MARK: - 图像统计

    /// 由 32-bit RGBA 像素缓冲计算一组归一化（0..1）统计量。
    /// - Parameters:
    ///   - pixels: 长度 = width * height * 4 的 RGBA 字节数组。
    ///   - width: 像素宽。
    ///   - height: 像素高。
    /// - Returns: 包含亮度均值、色彩丰富度、暖色占比、边缘密度的快照。
    private static func computeStats(pixels: [UInt8], width: Int, height: Int) -> ImageStats {
        let count = width * height
        guard count > 0 else {
            return ImageStats(meanLuminance: 0, colorfulness: 0, warmDominance: 0, edgeDensity: 0)
        }

        // 单遍累加：亮度、各通道和与二阶矩（方差用）、暖色占比、并缓存亮度数组。
        var sumLum: Float = 0
        var sumR: Float = 0
        var sumG: Float = 0
        var sumB: Float = 0
        var totalR2: Float = 0
        var totalG2: Float = 0
        var totalB2: Float = 0
        var warmSum: Float = 0
        var warmN: Float = 0
        var luminances = [Float](repeating: 0, count: count)

        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let r = Float(pixels[i]) / 255.0
                let g = Float(pixels[i + 1]) / 255.0
                let b = Float(pixels[i + 2]) / 255.0
                let lum = 0.299 * r + 0.587 * g + 0.114 * b
                luminances[y * width + x] = lum
                sumLum += lum
                sumR += r
                sumG += g
                sumB += b
                totalR2 += r * r
                totalG2 += g * g
                totalB2 += b * b
                // 暖色占比：R / (R+G+B)，黑像素（分母为 0）跳过以防除零。
                let denom = r + g + b
                if denom > 0 {
                    warmSum += r / denom
                    warmN += 1
                }
            }
        }

        let fcount = Float(count)
        let meanLum = sumLum / fcount
        let meanR = sumR / fcount
        let meanG = sumG / fcount
        let meanB = sumB / fcount

        // 色彩丰富度用各通道总体标准差近似（范围约 0..0.5）。
        let stdR = max(0, totalR2 / fcount - meanR * meanR).squareRoot()
        let stdG = max(0, totalG2 / fcount - meanG * meanG).squareRoot()
        let stdB = max(0, totalB2 / fcount - meanB * meanB).squareRoot()
        let colorfulness = (stdR + stdG + stdB) / 3.0

        let warmDominance = warmN > 0 ? warmSum / warmN : 0

        // 边缘密度：相邻像素亮度差超过阈值的像素比例（水平 + 垂直方向）。
        let edgeThreshold: Float = 0.12
        var edgeCount: Float = 0
        var pairCount: Float = 0
        for y in 0..<height {
            for x in 0..<width {
                let idx = y * width + x
                let lum = luminances[idx]
                if x + 1 < width {
                    pairCount += 1
                    if abs(lum - luminances[idx + 1]) > edgeThreshold { edgeCount += 1 }
                }
                if y + 1 < height {
                    let down = luminances[(y + 1) * width + x]
                    pairCount += 1
                    if abs(lum - down) > edgeThreshold { edgeCount += 1 }
                }
            }
        }
        let edgeDensity = pairCount > 0 ? edgeCount / pairCount : 0

        return ImageStats(
            meanLuminance: meanLum,
            colorfulness: colorfulness,
            warmDominance: warmDominance,
            edgeDensity: edgeDensity
        )
    }

    // MARK: - 标签生成

    /// 依据人脸数量与图像统计产出场景/物体标签。
    /// 置信度统一取 0.6~0.95，高于默认阈值 0.5，确保被分析管线采纳。
    private static func buildLabels(faceCount: Int, stats: ImageStats) -> [PhotoSceneClassification] {
        var labels: [PhotoSceneClassification] = []

        // 人物：检测到人脸即标记，置信度随人数上升（封顶 0.95）。
        if faceCount > 0 {
            let confidence = min(0.95, 0.75 + Float(faceCount) * 0.05)
            labels.append(PhotoSceneClassification(label: "人物", confidence: confidence))
        }

        // 昼夜：亮度低判夜景，否则白天。
        if stats.meanLuminance < 0.35 {
            labels.append(PhotoSceneClassification(label: "夜景", confidence: 0.8))
        } else {
            labels.append(PhotoSceneClassification(label: "白天", confidence: 0.8))
        }

        // 室内/户外：色彩丰富度低判室内。
        if stats.colorfulness < 0.15 {
            labels.append(PhotoSceneClassification(label: "室内", confidence: 0.7))
        } else {
            labels.append(PhotoSceneClassification(label: "户外", confidence: 0.7))
        }

        // 风景：色彩丰富且无人物。
        if stats.colorfulness > 0.25 && faceCount == 0 {
            labels.append(PhotoSceneClassification(label: "风景", confidence: 0.75))
        }

        // 食物：暖色占比高。
        if stats.warmDominance > 0.6 {
            labels.append(PhotoSceneClassification(label: "食物", confidence: 0.6))
        }

        // 文档：边缘密集且色彩单调。
        if stats.edgeDensity > 0.4 && stats.colorfulness < 0.1 {
            labels.append(PhotoSceneClassification(label: "文档", confidence: 0.7))
        }

        // 去重：同一标签仅保留首次出现。
        var seen = Set<String>()
        return labels.filter { seen.insert($0.label).inserted }
    }
}

/// 图像统计快照，所有字段均为 0..1 的归一化量。
private struct ImageStats {
    /// 亮度均值。
    let meanLuminance: Float
    /// 色彩丰富度（各通道标准差均值）。
    let colorfulness: Float
    /// 暖色占比（R / (R+G+B) 均值）。
    let warmDominance: Float
    /// 边缘密度（相邻像素亮度差超阈值的像素比例）。
    let edgeDensity: Float
}
