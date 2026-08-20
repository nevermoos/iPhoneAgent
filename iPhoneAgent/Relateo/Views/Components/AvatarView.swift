import SwiftUI

/// 头像色彩调色板：与视觉稿一致，按 蓝 / 紫 / 橙 / 绿 / 粉 循环。
enum AvatarPalette {
    static let colors: [Color] = [
        Color(red: 0.231, green: 0.510, blue: 0.925),   // 蓝 #3B82F6
        Color(red: 0.545, green: 0.361, blue: 0.965),   // 紫 #8B5CF6
        Color(red: 0.984, green: 0.573, blue: 0.235),   // 橙 #FB923C
        Color(red: 0.063, green: 0.725, blue: 0.506),   // 绿 #10B981
        Color(red: 0.925, green: 0.286, blue: 0.600),   // 粉 #EC4899
    ]

    /// 按姓名字符串哈希，确定性选取调色板中的颜色（同名同色、不同人不同色）。
    static func color(for name: String) -> Color {
        var hash = 0
        for char in name {
            hash = (hash &* 31) &+ Int(char.unicodeScalars.first?.value ?? 0)
        }
        return colors[abs(hash) % colors.count]
    }
}

/// 圆形头像组件：优先展示头像图，否则展示姓名首字占位。
///
/// 两种占位风格：
/// - `.solid`（默认，对应设计稿）：实色底 + 白色文字；
/// - `.tinted`：同色系 12% 浅底 + 同色文字（旧版视觉）。
struct AvatarView: View {
    enum PlaceholderStyle {
        case solid
        case tinted
    }

    let data: Data?
    let name: String
    var size: CGFloat = 48
    var style: PlaceholderStyle = .solid
    /// Hero 转场匹配 ID（非 `nil` 时施加 `matchedGeometryEffect`）。
    var matchedID: String? = nil

    @Environment(\.heroNamespace) private var namespace

    /// 根据姓名计算的头像主色（同名同色）。
    private var avatarColor: Color { AvatarPalette.color(for: name) }

    var body: some View {
        Group {
            if let data, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                let initial = String(name.trimmingCharacters(in: .whitespaces).prefix(1))
                Text(initial.isEmpty ? "?" : initial)
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(style == .solid ? .white : avatarColor)
            }
        }
        .frame(width: size, height: size)
        .background(placeholderBackground)
        .clipShape(Circle())
        .overlay(placeholderBorder)
        .matchedHero(matchedID, in: namespace)
    }

    @ViewBuilder
    private var placeholderBackground: some View {
        if data == nil {
            switch style {
            case .solid:
                Circle().fill(avatarColor.gradient)
            case .tinted:
                Circle().fill(avatarColor.opacity(0.12))
            }
        } else {
            Circle().fill(Color.clear)
        }
    }

    @ViewBuilder
    private var placeholderBorder: some View {
        if data == nil {
            switch style {
            case .solid:
                EmptyView()
            case .tinted:
                Circle().stroke(avatarColor.opacity(0.16), lineWidth: 1)
            }
        } else {
            EmptyView()
        }
    }
}

#Preview {
    VStack(spacing: 16) {
        HStack(spacing: 12) {
            AvatarView(data: nil, name: "林晚晴", size: 48)
            AvatarView(data: nil, name: "陈思远", size: 48)
            AvatarView(data: nil, name: "王梓涵", size: 48)
            AvatarView(data: nil, name: "李雪", size: 48)
            AvatarView(data: nil, name: "赵明宇", size: 48)
        }
        HStack(spacing: 12) {
            AvatarView(data: nil, name: "林晚晴", size: 64, style: .tinted)
            AvatarView(data: nil, name: "陈思远", size: 64, style: .tinted)
            AvatarView(data: nil, name: "王梓涵", size: 64, style: .tinted)
        }
        HStack(spacing: 12) {
            AvatarView(data: nil, name: "我", size: 44)
            AvatarView(data: nil, name: "张伟", size: 72)
        }
    }
    .padding()
    .background(Color.appBackground)
}
