import UIKit
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers

/// 图片处理助手：导入流程中复用（方向校正 / 缩放 / 压缩）。
enum ImageUtils {

    /// 从 UIImage 取得方向校正后的 CGImage。
    static func cgImage(from image: UIImage) -> CGImage? {
        if let cg = image.cgImage {
            return cg
        }
        if let ci = image.ciImage {
            let context = CIContext()
            return context.createCGImage(ci, from: ci.extent)
        }
        return nil
    }

    /// 等比缩放 UIImage，使最长边不超过 `maxDimension`。
    static func resized(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxDimension, longest > 0 else { return image }
        let scale = maxDimension / longest
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        UIGraphicsBeginImageContextWithOptions(newSize, false, 1)
        image.draw(in: CGRect(origin: .zero, size: newSize))
        let result = UIGraphicsGetImageFromCurrentImageContext() ?? image
        UIGraphicsEndImageContext()
        return result
    }

    /// 压缩为 JPEG 数据。
    static func jpegData(from image: UIImage, quality: CGFloat = 0.85) -> Data? {
        image.jpegData(compressionQuality: quality)
    }

    /// 将 `CGImage` 编码为 JPEG 二进制数据（internal，跨文件可复用）。
    ///
    /// 使用 `CGImageDestinationCreateWithData` + JPEG 类型实现，
    /// 不依赖 UIKit 的 `UIImage`，可安全用于非主线程的人脸聚类流程。
    /// - Parameters:
    ///   - cgImage: 待编码的位图。
    ///   - quality: 压缩质量（0~1），默认 0.85。
    /// - Returns: JPEG 二进制数据；编码失败返回 `nil`。
    static func jpegData(from cgImage: CGImage, quality: CGFloat = 0.85) -> Data? {
        let type = UTType.jpeg.identifier as CFString
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData,
            type,
            1,
            nil
        ) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality
        ]
        CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
