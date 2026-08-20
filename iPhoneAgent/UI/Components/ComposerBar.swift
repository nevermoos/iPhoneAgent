// iPhoneAgent · UI Layer
// 输入条（设计稿 Composer）：单块白色圆角药丸（圆角 24 + 发丝边框 + 投影），
// 内含「+」相册选图按钮、多行文本框与右侧圆形发送/停止按钮。
//
// 多模态支持：当启用的端侧模型是多模态（VLM，如 Qwen3.5-2B/4B-Omni）时显示「+」按钮，
// 点击调起系统相册选择器（PhotosPicker，iOS 16+，无需相册权限），选图后降采样到
// 不超过 1024px 的 JPEG（兼顾 VLM 输入尺寸与存档体积），以缩略图形式贴在输入框上方，
// 用户可点 ✕ 移除。发送时图片随文本一起喂给多模态推理引擎。

import SwiftUI
import PhotosUI
import UIKit

struct ComposerBar: View {
    @Binding var text: String
    /// 已选图片（降采样后的 JPEG Data）；nil 表示未选图。
    @Binding var pickedImage: Data?
    /// PhotosPicker 的选择项；ChatView 持有，onChange 时加载为 Data。
    @Binding var photoSelection: PhotosPickerItem?
    /// 当前启用的端侧模型是否支持多模态（决定「+」按钮显隐）。
    var multimodalEnabled: Bool
    var isProcessing: Bool
    var onSend: () -> Void
    var onStop: () -> Void

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isProcessing
    }

    var body: some View {
        VStack(spacing: 8) {
            // 已选图片缩略图（带移除按钮）
            if let pickedImage, let ui = UIImage(data: pickedImage) {
                HStack(spacing: 8) {
                    Image(uiImage: ui)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Theme.hairline, lineWidth: 0.8)
                        )
                    Spacer()
                    Button {
                        self.pickedImage = nil
                        self.photoSelection = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(.horizontal, 4)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }

            HStack(spacing: 8) {
                // 「+」按钮：打开相册选图（仅多模态模型启用时显示）
                if multimodalEnabled {
                    PhotosPicker(selection: $photoSelection, matching: .images, photoLibrary: .shared()) {
                        Image(systemName: "plus")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 36, height: 36)
                            .background(Theme.quietSurface, in: Circle())
                    }
                    .disabled(isProcessing)
                    .accessibilityLabel("从相册选择图片")
                }

                TextField("问点什么，或分析你的健康、照片与位置…", text: $text, axis: .vertical)
                    .font(Theme.fontBody)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1...5)
                    .padding(.vertical, 11)

                Button {
                    isProcessing ? onStop() : onSend()
                } label: {
                    Image(systemName: isProcessing ? "stop.fill" : "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(
                            isProcessing ? Theme.danger : Theme.accent,
                            in: Circle()
                        )
                }
                .disabled(!isProcessing && !canSend)
                .opacity(isProcessing || canSend ? 1 : 0.4)
            }
        }
        .padding(6)
        .surfaceCard(radius: Theme.radiusLarge, elevation: .composer)
        .padding(.horizontal, Theme.spacing)
        .padding(.vertical, 10)
        .background(Theme.background)
        // 选图后异步加载并降采样；photosSelection 清空（发送/移除）时不做事。
        .onChange(of: photoSelection) { _, newValue in
            guard let item = newValue else { return }
            Task {
                if let raw = try? await item.loadTransferable(type: Data.self),
                   let scaled = downscaleImageData(raw, maxDimension: 1024) {
                    await MainActor.run { self.pickedImage = scaled }
                }
            }
        }
        .animation(.easeInOut(duration: 0.18), value: pickedImage != nil)
    }
}

/// 把任意图片 Data 降采样到不超过 maxDimension 的 JPEG。
/// 用途：相册原图可能是数 MB 的 HEIC/JPEG，VLM 输入无需那么大，且存档体积会膨胀；
/// 统一缩到 1024px + JPEG 0.85，兼顾清晰度、推理速度与存档大小。
private func downscaleImageData(_ data: Data, maxDimension: CGFloat = 1024) -> Data? {
    guard let image = UIImage(data: data) else { return nil }
    let size = image.size
    guard size.width > 0, size.height > 0 else { return nil }
    let longest = max(size.width, size.height)
    if longest <= maxDimension {
        // 已足够小：统一重编码为 JPEG（避免 HEIC 等格式给 VLM/存档带来兼容问题）。
        return image.jpegData(compressionQuality: 0.85)
    }
    let scale = maxDimension / longest
    let newSize = CGSize(width: (size.width * scale).rounded(),
                         height: (size.height * scale).rounded())
    let format = UIGraphicsImageRendererFormat.default()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
    let resized = renderer.image { _ in
        image.draw(in: CGRect(origin: .zero, size: newSize))
    }
    return resized.jpegData(compressionQuality: 0.85)
}
