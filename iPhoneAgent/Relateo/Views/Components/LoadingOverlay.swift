import SwiftUI

/// 处理中遮罩层：可选展示进度百分比。
struct LoadingOverlay: View {
    let isShowing: Bool
    var progress: Float?
    var title: String = "处理中…"

    var body: some View {
        if isShowing {
            ZStack {
                Color.appScrim
                    .ignoresSafeArea()
                VStack(spacing: Spacing.sm) {
                    ProgressView(value: progress.map(Double.init))
                        .progressViewStyle(.circular)
                        .tint(.white)
                    if let progress {
                        Text("\(Int(progress * 100))%")
                            .foregroundStyle(.white)
                            .appStyle(.subheadline)
                    }
                    Text(title)
                        .foregroundStyle(.white)
                        .appStyle(.subheadline)
                }
                .padding(Spacing.md)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Radius.md))
            }
            .ignoresSafeArea()
        }
    }
}
