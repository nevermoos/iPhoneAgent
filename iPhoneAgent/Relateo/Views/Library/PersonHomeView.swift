// iPhoneAgent · UI Layer
// 人脉库首页（设计稿 03）：顶栏「人脉」+ 搜索 icon；下方两枚并排按钮「新增人脉 / 关系图谱」；
// 「全部人脉」小标题 + 白卡列表行（圆形彩色头像 + 姓名 + 关系 · N 张合影）。
//
// 与原 PersonLibraryView 的差异：去掉顶栏两个胶囊按钮与齿轮入口（齿轮随 Tab 化设置走），
// 去掉搜索输入条和标签筛选条，简化为「搜索 icon 跳转 + 白卡列表行」。

import SwiftUI
import SwiftData

struct PersonHomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Person.updatedAt, order: .reverse) private var people: [Person]

    @Binding var path: NavigationPath

    var body: some View {
        // horizontalPadding 传 0：水平缩进由内部各区块的 Theme.spacing 统一提供，
        // 避免 FullScreenContainer 的 16pt 与内部 padding 叠加导致标题双重缩进、与其他 Tab 不对齐。
        FullScreenContainer(content: {
            VStack(spacing: 0) {
                header
                actionRow
                sectionTitle
                listContent
            }
        }, horizontalPadding: 0)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        // 一级页面显式要求显示底部 Tab 栏，保证从二级返回时 Tab 栏与页面同步出现。
        .toolbar(.visible, for: .tabBar)
    }

    // MARK: - 头部

    private var header: some View {
        HStack(alignment: .center) {
            Text("人脉")
                .font(Theme.fontLargeTitle)
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            // 搜索 icon（点击进入搜索态：保持简单，pop 一个临时搜索 sheet 由 SearchPersonView 承载）
            Button {
                path.append(Route.personSearch)
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(Theme.surface, in: Circle())
                    .overlay(Circle().stroke(Theme.hairline, lineWidth: 0.8))
            }
        }
        .padding(.horizontal, Theme.spacing)
        .padding(.top, 4)
    }

    // MARK: - 操作行（新增人脉 + 关系图谱）

    private var actionRow: some View {
        HStack(spacing: 10) {
            // 新增人物（白底 + 描边，与关系图谱样式一致）
            Button {
                path.append(Route.addSource)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .bold))
                    Text("新增人物")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Theme.hairline, lineWidth: 0.8)
                )
            }
            .buttonStyle(.plain)

            // 关系图谱（白底 + 紫字 + 描边）
            Button {
                path.append(Route.relationshipGraph)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.system(size: 15, weight: .semibold))
                    Text("关系图谱")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Theme.hairline, lineWidth: 0.8)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Theme.spacing)
        .padding(.top, 14)
    }

    // MARK: - 全部人脉

    private var sectionTitle: some View {
        HStack {
            Text("全部人脉")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            Text("\(people.count) 位")
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, Theme.spacing)
        .padding(.top, 22)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var listContent: some View {
        if people.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(people, id: \.id) { person in
                        NavigationLink(value: Route.personDetail(id: person.id)) {
                            HomePersonRow(person: person)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Theme.spacing)
                .padding(.bottom, 24)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "person.2.slash")
                .font(.system(size: 36))
                .foregroundStyle(Theme.textSecondary)
            Text("还没有人脉")
                .font(Theme.fontBody)
                .foregroundStyle(Theme.textPrimary)
            Text("从「新增人物」录入，或导入相册人脸聚类。")
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 列表行

private struct HomePersonRow: View {
    let person: Person

    var body: some View {
        HStack(spacing: 12) {
            avatar
            VStack(alignment: .leading, spacing: 3) {
                Text(person.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(rowSubtitle)
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
    }

    /// 头像：真实头像 → 首字 + 主色填充。
    @ViewBuilder
    private var avatar: some View {
        let size: CGFloat = 44
        if let data = person.avatarData, let ui = UIImage(data: data) {
            Image(uiImage: ui)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
        } else {
            Circle()
                .fill(avatarColor.gradient)
                .frame(width: size, height: size)
                .overlay(
                    Text(String(person.name.first ?? "?"))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                )
        }
    }

    /// 主色：首个标签色 → 姓名哈希色。
    private var avatarColor: Color {
        if let first = person.tags.first {
            return Color(hex: first.colorHex)
        }
        return AvatarPalette.color(for: person.name)
    }

    /// 副标题：「关系 · N 张合影」。
    private var rowSubtitle: String {
        let role = person.role?.nonEmpty ?? defaultRole
        let count = person.images.count
        return "\(role) · \(count) 张合影"
    }

    /// 缺角色时回退到「联系人」。
    private var defaultRole: String {
        switch person.sourceType {
        case .manual: return "联系人"
        case .contacts: return "通讯录"
        case .wechatScreenshot: return "微信"
        case .photo: return "相册识别"
        case .aiImport: return "AI 提取"
        }
    }
}

#Preview {
    NavigationStack {
        PersonHomeView(path: .constant(NavigationPath()))
            .modelContainer(.preview)
    }
}
