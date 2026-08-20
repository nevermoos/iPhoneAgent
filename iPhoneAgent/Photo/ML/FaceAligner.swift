// FaceAligner.swift
// 人脸对齐：用 Vision 关键点检测提取 ArcFace 标准 5 点（左眼、右眼、鼻尖、左嘴角、右嘴角），
// 计算相似变换（旋转+缩放+平移，等价于参考工程的 cv::estimateAffinePartial2D），
// 把人脸对齐裁剪到 112×112——这正是 ArcFace 类识别模型（FaceEmbedding.mlmodel）所要求的输入。
//
// 这是「聚类准确」的根本前提：不对齐直接喂模型，眼睛/鼻/嘴不在标准位置，embedding 近乎随机。

import Vision
import UIKit
import CoreGraphics

/// 人脸对齐结果。
struct AlignedFace {
    /// 归一化人脸框（Vision 坐标，原点左下），用于落盘。
    let boundingBox: CGRect
    /// 已对齐到 112×112 的人脸 CGImage。
    let alignedImage: CGImage
}

/// ArcFace 标准 5 点对齐器。
struct FaceAligner {

    /// 对齐输出尺寸（与 FaceEmbedding.mlmodel 输入一致）。
    static let alignedSize = 112

    /// 最小双眼像素间距：低于此值认为人脸太小/侧脸，无法可靠对齐，直接丢弃。
    /// 参考工程对过小人脸也会过滤。
    static let minEyeDistancePixels: CGFloat = 16

    // ArcFace 标准目标点（112×112，原点左上）。
    // 与参考工程 GYFaceImageClusterUtil.mm 的 arcface_dst 完全一致。
    private static let arcfaceDstTopLeft: [(CGFloat, CGFloat)] = [
        (38.2946, 51.6963),  // 左眼
        (73.5318, 51.5014),  // 右眼
        (56.0252, 71.7366),  // 鼻尖
        (41.5493, 92.3655),  // 左嘴角
        (70.7299, 92.2041)   // 右嘴角
    ]

    /// 检测人脸并对齐。
    /// - Parameter cgImage: 原图 CGImage。
    /// - Returns: 对齐后的人脸列表（可能因过小/无关键点而少于检测数）。
    static func detectAndAlign(cgImage: CGImage) -> [AlignedFace] {
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        let W = CGFloat(cgImage.width)
        let H = CGFloat(cgImage.height)

        var results: [AlignedFace] = []
        for obs in (request.results ?? []) {
            guard let landmarks = obs.landmarks,
                  let pts = fivePoints(from: landmarks, width: W, height: H) else {
                continue
            }
            // 双眼间距过小 → 丢弃
            let dx = pts[1].x - pts[0].x
            let dy = pts[1].y - pts[0].y
            let eyeDist = sqrt(dx * dx + dy * dy)
            if eyeDist < minEyeDistancePixels { continue }

            guard let aligned = align(source: cgImage, srcPoints: pts, width: W, height: H) else {
                continue
            }
            results.append(AlignedFace(boundingBox: obs.boundingBox, alignedImage: aligned))
        }
        return results
    }

    // MARK: - 从 Vision 关键点提取 5 点

    /// 从 Vision 人脸关键点中提取 ArcFace 标准 5 点（图像像素坐标，原点左下）。
    ///
    /// 关键修正：Vision 的 `normalizedPoints` 是相对**人脸检测框**的归一化坐标，
    /// 不是相对整图的坐标。直接乘以图像尺寸会得到错误坐标，导致对齐完全失败、
    /// embedding 近乎随机——这是早期聚类不准的根因之一。
    /// 正确做法：用 `pointsInImage(imageSize:)` 直接拿相对整图的像素坐标。
    private static func fivePoints(from landmarks: VNFaceLandmarks2D,
                                   width: CGFloat, height: CGFloat) -> [CGPoint]? {
        guard let leftEye = landmarks.leftEye,
              let rightEye = landmarks.rightEye,
              let nose = landmarks.nose,
              let outerLips = landmarks.outerLips else {
            return nil
        }
        let imgSize = CGSize(width: width, height: height)
        let le = centroid(of: leftEye, imageSize: imgSize)
        let re = centroid(of: rightEye, imageSize: imgSize)
        let nosePt = centroid(of: nose, imageSize: imgSize)

        // 按空间位置确定左右眼（避免「左眼」命名歧义）：x 较小者为图像左侧眼。
        let (eyeLeft, eyeRight) = le.x < re.x ? (le, re) : (re, le)

        // 嘴角：outerLips 最左/最右点
        let lipPts = points(of: outerLips, imageSize: imgSize)
        guard let lipLeft = lipPts.min(by: { $0.x < $1.x }),
              let lipRight = lipPts.max(by: { $0.x < $1.x }) else {
            return nil
        }

        // 顺序与 arcfaceDst 一致：左眼、右眼、鼻尖、左嘴角、右嘴角
        return [eyeLeft, eyeRight, nosePt, lipLeft, lipRight]
    }

    private static func centroid(of region: VNFaceLandmarkRegion2D,
                                 imageSize: CGSize) -> CGPoint {
        let pts = points(of: region, imageSize: imageSize)
        guard !pts.isEmpty else { return .zero }
        let sx = pts.reduce(0) { $0 + $1.x }
        let sy = pts.reduce(0) { $0 + $1.y }
        return CGPoint(x: sx / CGFloat(pts.count), y: sy / CGFloat(pts.count))
    }

    /// Vision 区域点 → 图像像素坐标（原点左下）。
    /// 使用 `pointsInImage(imageSize:)`（自动处理「相对人脸框」的归一化基准），
    /// 而非 `normalizedPoints`（其基准是人脸框，需另做换算）。
    private static func points(of region: VNFaceLandmarkRegion2D,
                               imageSize: CGSize) -> [CGPoint] {
        let count = region.pointCount
        let raw = region.pointsInImage(imageSize: imageSize)
        var result: [CGPoint] = []
        result.reserveCapacity(count)
        for i in 0..<count {
            result.append(raw[i])
        }
        return result
    }

    // MARK: - 相似变换 + 对齐裁剪

    /// 计算相似变换并把源图对齐裁剪到 112×112。
    private static func align(source: CGImage, srcPoints: [CGPoint], width: CGFloat, height: CGFloat) -> CGImage? {
        let size = CGFloat(alignedSize)
        // 目标点转为 CG 原点左下（ArcFace 定义为左上，故 y 翻转）
        let dstPoints = arcfaceDstTopLeft.map { CGPoint(x: $0.0, y: size - $0.1) }

        guard let M = similarityTransform(src: srcPoints, dst: dstPoints) else { return nil }

        guard let ctx = CGContext(
            data: nil,
            width: alignedSize,
            height: alignedSize,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }

        // 黑色背景（与参考工程 BORDER_CONSTANT 一致）
        ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))

        // CTM = 相似变换：源像素坐标 → 目标 112×112 坐标
        ctx.concatenate(M)
        // 在源图自身坐标系绘制（CTM 负责映射到目标）
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))

        return ctx.makeImage()
    }

    /// 最小二乘相似变换（4 自由度：缩放+旋转+平移），等价于 cv::estimateAffinePartial2D。
    /// 返回 CGAffineTransform，满足 dst ≈ M · src。
    private static func similarityTransform(src: [CGPoint], dst: [CGPoint]) -> CGAffineTransform? {
        let n = src.count
        guard n == dst.count, n >= 2 else { return nil }

        // 中心化
        let smx = src.reduce(0) { $0 + $1.x } / CGFloat(n)
        let smy = src.reduce(0) { $0 + $1.y } / CGFloat(n)
        let dmx = dst.reduce(0) { $0 + $1.x } / CGFloat(n)
        let dmy = dst.reduce(0) { $0 + $1.y } / CGFloat(n)

        var sxx: CGFloat = 0, syy: CGFloat = 0, sxX: CGFloat = 0, syY: CGFloat = 0, sxY: CGFloat = 0, syX: CGFloat = 0
        for i in 0..<n {
            let x = src[i].x - smx
            let y = src[i].y - smy
            let X = dst[i].x - dmx
            let Y = dst[i].y - dmy
            sxx += x * x
            syy += y * y
            sxX += x * X
            syY += y * Y
            sxY += x * Y
            syX += y * X
        }
        let d = sxx + syy
        guard d > 0 else { return nil }
        let a = (sxX + syY) / d
        let b = (sxY - syX) / d
        let tx = dmx - a * smx + b * smy
        let ty = dmy - b * smx - a * smy

        // [a -b; b a] · [x;y] + [tx;ty]
        return CGAffineTransform(a: a, b: b, c: -b, d: a, tx: tx, ty: ty)
    }
}
