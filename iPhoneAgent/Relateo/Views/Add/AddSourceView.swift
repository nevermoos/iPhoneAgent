import SwiftUI

/// 添加 Tab 入口：相册聚类 / 微信截图 / 通讯录 / 手动建卡 + AI 智能补全。
///
/// 对应设计稿「添加人脉」页：四个来源卡（彩色图标块 + 标题 + 副标题 + 右箭头），
/// 底部为「AI 智能补全」渐变主色大卡与解析入口按钮。
struct AddSourceView: View {
    @Binding var path: NavigationPath

    var body: some View {
        FullScreenContainer {
            ScrollView {
                VStack(spacing: Spacing.md) {
                    // 四个来源
                    sourceCard(icon: "photo.on.rectangle.angled",
                               tint: Color.appPrimary,
                               title: "从相册聚类",
                               subtitle: "扫描相册人脸，自动分组并建档") {
                        PhotoImportView(path: $path)
                    }
                    sourceCard(icon: "message.rectangle",
                               tint: Color.appSuccess,
                               title: "微信截图导入",
                               subtitle: "OCR 解析主页 / 聊天截图，提取关键信息") {
                        WeChatOCRImportView(path: $path)
                    }
                    sourceCard(icon: "person.crop.rectangle.stack",
                               tint: Color.appWarning,
                               title: "通讯录导入",
                               subtitle: "批量勾选系统联系人，按姓名去重") {
                        ContactsImportView(path: $path)
                    }
                    sourceCard(icon: "square.and.pencil",
                               tint: Color(red: 0.560, green: 0.360, blue: 1.0),
                               title: "手动建卡",
                               subtitle: "自由添加人物、标签、关键时刻") {
                        ManualPersonAddView()
                    }

                    // AI 智能补全大卡
                    aiCompletionCard
                }
                .padding(.top, Spacing.xs)
                .padding(.bottom, Spacing.xxl)
            }
        }
        .immersiveToolbar()
        .navigationTitle("添加人脉")
    }

    // MARK: - 来源卡

    private func sourceCard<Content: View>(icon: String,
                                           tint: Color,
                                           title: String,
                                           subtitle: String,
                                           @ViewBuilder destination: @escaping () -> Content) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: Spacing.md) {
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .semibold))
                    .frame(width: 52, height: 52)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.md))
                    .foregroundStyle(tint)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(title)
                        .appStyle(.headline)
                        .foregroundStyle(Color.appTextPrimary)
                    Text(subtitle)
                        .appStyle(.subheadline)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(Color.appTextTertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .appCard(elevation: .raised)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title)，\(subtitle)")
    }

    // MARK: - AI 智能补全卡

    private var aiCompletionCard: some View {
        NavigationLink(value: Route.aiAnalysisImport) {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                HStack(spacing: Spacing.xs) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 18, weight: .semibold))
                    Text("AI 智能补全")
                        .font(.appHeadline)
                }
                .foregroundStyle(.white)

                Text("从截图与对话提取信息，AI 自动补全字段")
                    .font(.appSubhead)
                    .foregroundStyle(.white.opacity(0.85))

                HStack {
                    Spacer()
                    HStack(spacing: Spacing.xxs) {
                        Text("AI 智能解析")
                        Image(systemName: "arrow.right")
                    }
                    .font(.appSubhead.weight(.semibold))
                    .foregroundStyle(Color.appPrimary)
                    .padding(.horizontal, Spacing.lg)
                    .padding(.vertical, Spacing.xs + 2)
                    .background(Capsule().fill(Color.white))
                }
            }
            .padding(Spacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Radius.xl, style: .continuous)
                    .fill(Color.appPrimary.gradient)
            )
            .appShadow(.floating)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("AI 智能补全：从截图与对话提取信息")
    }
}

#Preview {
    NavigationStack {
        AddSourceView(path: .constant(NavigationPath()))
    }
}
