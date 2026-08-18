// iPhoneAgent · UI Layer
// 玻璃药丸修饰：现在还原为设计稿的白色卡片外观（圆角 + 发丝边框 + 投影）。
// 大圆角（≥20）用于输入条（composer 投影），其余用于建议卡片（chip 投影）。

import SwiftUI

extension View {
    func glassPill(cornerRadius: CGFloat) -> some View {
        let elevation: Theme.Elevation = cornerRadius >= 20 ? .composer : .chip
        return self.surfaceCard(radius: cornerRadius, elevation: elevation)
    }
}
