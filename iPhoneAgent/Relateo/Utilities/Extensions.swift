import SwiftUI
import Foundation

// MARK: - Color

extension Color {
    /// 由 `#RRGGBB` / `RRGGBB` 十六进制字符串构造颜色。
    init(hex: String) {
        var hexString = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if hexString.hasPrefix("#") {
            hexString.removeFirst()
        }
        var rgb: UInt64 = 0
        Scanner(string: hexString).scanHexInt64(&rgb)
        let red = Double((rgb >> 16) & 0xFF) / 255.0
        let green = Double((rgb >> 8) & 0xFF) / 255.0
        let blue = Double(rgb & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1)
    }
}

// MARK: - Date

extension Date {
    /// 形如 "2024年8月4日" 的简短本地化字符串。
    var shortString: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: self)
    }
}

// MARK: - String

extension String {
    /// 是否为空白（仅含空格/换行）。
    var isBlank: Bool {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 空白时返回 nil，否则返回去空白后的原值。
    var nonEmpty: String? {
        isBlank ? nil : self
    }

    /// 去除首尾空白与换行后的副本。
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - View（通用 Alert 包装）

extension View {
    /// 将 `message` 绑定包装为统一的错误 Alert。
    /// 使用方式：`@State private var errorMessage: String?`，然后 `.relateoErrorAlert(message: $errorMessage)`。
    func relateoErrorAlert(message: Binding<String?>) -> some View {
        self.alert("出错了", isPresented: Binding(
            get: { message.wrappedValue != nil },
            set: { presented in
                if !presented { message.wrappedValue = nil }
            }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
