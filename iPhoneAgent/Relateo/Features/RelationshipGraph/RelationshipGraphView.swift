import SwiftUI
import SwiftData
import UIKit

/// 关系图谱节点：以归一化坐标（中心为 0,0，半径约 1）描述布局。
private struct GraphNode: Identifiable {
    let id: UUID
    let nx: CGFloat
    let ny: CGFloat
    let isMe: Bool
    let label: String
    let avatarData: Data?
    let degree: Int
}

/// 关系图谱：以「我」为中心的网络画布 + 底部洞察卡。
///
/// 对应设计稿「关系图谱」：
/// - 顶部蓝色渐变 hero「关系图谱」标题 + 「N 位联系人 · M 条关系」副标题；
/// - 搜索框 + 分段筛选（全部 / 同事 / 家人 / 大学同学）；
/// - 深色画布（圆角胶囊化矩形），中心「我」+ 同心圆 + 卫星节点 + 带关系标签的连线；
/// - 底部图例（同事 / 家人 / 大学同学）+ 选中节点的洞察卡。
struct RelationshipGraphView: View {
    @Query(sort: \Person.name) private var persons: [Person]
    @Environment(RelateoEnvironment.self) private var env

    @State private var selectedID: UUID?
    @State private var insightText: String = ""
    @State private var isAnalyzing = false
    @State private var insightError: String?
    @State private var appeared = false

    /// 关系图谱筛选维度。
    private enum GraphRelationshipFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case colleague = "同事"
        case family = "家人"
        case classmate = "大学同学"
        var id: String { rawValue }
    }

    @State private var searchText = ""
    @State private var relationshipFilter: GraphRelationshipFilter = .all

    /// 固定「我」节点 id，便于绘制中心连线。
    private let meID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    var body: some View {
        FullScreenContainer {
            VStack(spacing: Spacing.sm) {
                heroHeader
                searchAndFilter
                graphCanvas
                legendBar
                if let person = selectedPerson {
                    detailCard(person)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    hintCard
                }
            }
            .padding(.vertical, Spacing.md)
        }
        .immersiveToolbar()
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .relateoErrorAlert(message: $insightError)
        .onAppear { withAnimation(AppMotion.smooth) { appeared = true } }
    }

    // MARK: - Hero 头部（蓝色渐变，对应设计稿）

    private var heroHeader: some View {
        ZStack(alignment: .leading) {
            LinearGradient(colors: [
                Color(red: 0, green: 0.4, blue: 0.8),
                Color(red: 0, green: 0.298, blue: 0.6)
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
            .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))

            Image(systemName: "person.2.fill")
                .font(.system(size: 92))
                .foregroundStyle(.white.opacity(0.10))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding([.top, .trailing], Spacing.lg)
                .clipped()

            VStack(alignment: .leading, spacing: 6) {
                Text("关系图谱")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                Text("\(persons.count) 位联系人 · \(relationCount) 条关系")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .padding(Spacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 132)
        .padding(.horizontal, Spacing.md)
    }

    // MARK: - 搜索 + 分段筛选（对应设计稿）

    private var searchAndFilter: some View {
        VStack(spacing: Spacing.xs) {
            HStack(spacing: Spacing.xs) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color.appTextSecondary)
                TextField("搜索姓名", text: $searchText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color.appTextTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.system(size: 15))
            .padding(.horizontal, Spacing.sm)
            .padding(.vertical, 10)
            .background(Color.fillSecondary, in: RoundedRectangle(cornerRadius: Radius.md))
            .padding(.horizontal, Spacing.md)

            Picker("关系筛选", selection: $relationshipFilter) {
                ForEach(GraphRelationshipFilter.allCases) { f in
                    Text(f.rawValue).tag(f)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, Spacing.md)
        }
    }

    // MARK: - 图例（对应设计稿底部图例）

    private var legendBar: some View {
        HStack(spacing: Spacing.md) {
            ForEach(["同事", "家人", "大学同学"], id: \.self) { name in
                HStack(spacing: 6) {
                    Circle()
                        .fill(colorForTag(name))
                        .frame(width: 10, height: 10)
                    Text(name)
                        .font(.appCaption)
                        .foregroundStyle(Color.appTextSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.md)
    }

    // MARK: - 深色画布

    private var graphCanvas: some View {
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let scale = min(geo.size.width, geo.size.height) / 2 - 56
            let nodePos = Dictionary(uniqueKeysWithValues: nodes.map {
                ($0.id, CGPoint(x: center.x + $0.nx * scale, y: center.y + $0.ny * scale))
            })
            ZStack {
                // 深色画布背景
                RoundedRectangle(cornerRadius: Radius.xl, style: .continuous)
                    .fill(
                        LinearGradient(colors: [
                            Color(red: 0.035, green: 0.063, blue: 0.137),
                            Color(red: 0.058, green: 0.082, blue: 0.176)
                        ], startPoint: .top, endPoint: .bottom)
                    )

                // 同心圆环 + 连线
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width / 2, y: size.height / 2)
                    let s = min(size.width, size.height) / 2 - 56
                    for ring in 1...3 {
                        let radius = CGFloat(ring) * s / 3
                        var path = Path()
                        path.addEllipse(in: CGRect(x: c.x - radius, y: c.y - radius,
                                                   width: radius * 2, height: radius * 2))
                        ctx.stroke(path, with: .color(Color.white.opacity(0.05)),
                                   lineWidth: 1)
                    }

                    for edge in labeledEdges {
                        guard let a = nodePos[edge.from], let b = nodePos[edge.to] else { continue }
                        var path = Path()
                        path.move(to: a)
                        path.addLine(to: b)
                        let toMe = edge.to == meID || edge.from == meID
                        ctx.stroke(path, with: .color(Color.white.opacity(toMe ? 0.35 : 0.12 + 0.15 * edge.weight)),
                                   lineWidth: toMe ? 1.5 : 1)
                    }
                }

                if visiblePersons.isEmpty {
                    VStack(spacing: Spacing.sm) {
                        Image(systemName: "person.2.slash")
                            .font(.system(size: 40))
                            .foregroundStyle(Color.white.opacity(0.5))
                        Text("还没有人物，去「添加」里导入吧")
                            .font(.appSubhead)
                            .foregroundStyle(Color.white.opacity(0.7))
                    }
                }

                ForEach(nodes) { node in
                    nodeButton(node: node, center: center, scale: scale)
                }

                // 连线关系标签（同事 / 家人 / 大学同学 …）
                ForEach(Array(labeledEdges.enumerated()), id: \.offset) { _, edge in
                    if let a = nodePos[edge.from], let b = nodePos[edge.to], !edge.label.isEmpty {
                        Text(edge.label)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.black.opacity(0.5)))
                            .position(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 节点

    private func nodeButton(node: GraphNode, center: CGPoint, scale: CGFloat) -> some View {
        let pt = CGPoint(x: center.x + node.nx * scale, y: center.y + node.ny * scale)
        let base: CGFloat = node.isMe ? 56 : 38 + min(CGFloat(node.degree), 8) * 2.5
        let selected = selectedID == node.id
        return Button {
            Haptics.selection()
            withAnimation(AppMotion.snappy) {
                selectedID = node.id
                insightText = ""
            }
        } label: {
            nodeShape(node: node, size: base, selected: selected)
        }
        .buttonStyle(.plain)
        .position(pt)
        .scaleEffect(appeared ? 1 : 0.01)
        .animation(AppMotion.bouncy, value: appeared)
    }

    @ViewBuilder
    private func nodeShape(node: GraphNode, size: CGFloat, selected: Bool) -> some View {
        ZStack {
            nodeCircleBackground(node: node, size: size)
                .overlay(Circle().stroke(selected ? Color.white : Color.white.opacity(0.2),
                                         lineWidth: selected ? 3 : 1.5))
                .shadow(color: selected ? Color.appPrimary.opacity(0.6) : .clear, radius: 12, y: 2)

            if node.isMe {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.42))
                    .foregroundStyle(.white)
            } else if let data = node.avatarData, let img = UIImage(data: data) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else {
                Text(String((node.label.first ?? "?")))
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(.white)
            }

            Text(node.isMe ? "我" : node.label)
                .font(.appCaption)
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .padding(.horizontal, Spacing.xs)
                .padding(.vertical, 2)
                .background(Color.black.opacity(0.35), in: Capsule())
                .offset(y: size / 2 + 12)
        }
    }

    /// 节点圆心填充：我→主色；他人占位→同色系渐变；有头像→透明。
    @ViewBuilder
    private func nodeCircleBackground(node: GraphNode, size: CGFloat) -> some View {
        if node.isMe {
            Circle()
                .fill(Color.appPrimary)
                .frame(width: size, height: size)
        } else if node.avatarData == nil {
            Circle()
                .fill(AvatarPalette.color(for: node.label).gradient)
                .frame(width: size, height: size)
        } else {
            Circle()
                .fill(Color.clear)
                .frame(width: size, height: size)
        }
    }

    // MARK: - 底部洞察卡

    private var hintCard: some View {
        VStack(spacing: Spacing.xs) {
            Text("点选任一人物节点")
                .font(.appHeadline)
                .foregroundStyle(Color.appTextPrimary)
            Text("AI 将围绕该人物分析关系并给出维系建议")
                .font(.appCaption)
                .foregroundStyle(Color.appTextSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(Spacing.md)
        .background(RoundedRectangle(cornerRadius: Radius.lg).fill(Color.appSurface))
        .appShadow(.floating)
    }

    @ViewBuilder
    private func detailCard(_ person: Person) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(spacing: Spacing.sm) {
                AvatarView(data: person.avatarData, name: person.name, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(person.name)
                        .font(.appHeadline)
                        .foregroundStyle(Color.appTextPrimary)
                    Text(detailSubtitle(for: person))
                        .font(.appCaption)
                        .foregroundStyle(Color.appTextSecondary)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    withAnimation(AppMotion.snappy) {
                        selectedID = nil
                        insightText = ""
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.appTextTertiary)
                }
                .buttonStyle(.plain)
            }

            if !insightText.isEmpty {
                ScrollView {
                    Text(insightText)
                        .font(.appSubhead)
                        .foregroundStyle(Color.appTextPrimary)
                        .bodyTextSafe()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 160)
            }

            Button {
                Task { await runInsight(for: person) }
            } label: {
                HStack(spacing: Spacing.xs) {
                    Image(systemName: "sparkles")
                    if isAnalyzing {
                        ProgressView().scaleEffect(0.8).tint(.white)
                        Text("AI 关系中…")
                    } else {
                        Text("AI 关系洞察")
                    }
                }
                .font(.appSubhead.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(RoundedRectangle(cornerRadius: Radius.md).fill(Color.appPrimary.gradient))
            }
            .buttonStyle(.plain)
            .disabled(isAnalyzing)
        }
        .padding(Spacing.md)
        .background(RoundedRectangle(cornerRadius: Radius.lg).fill(Color.appSurface))
        .appShadow(.floating)
    }

    /// 详情卡副标题：「身份 · N 次互动 · M 个关联」。
    private func detailSubtitle(for person: Person) -> String {
        var parts: [String] = []
        if let role = person.role?.nonEmpty { parts.append(role) }
        parts.append("\(person.images.count + person.moments.count) 次互动")
        let associations = persons.filter { other in
            other.id != person.id && sharedTagCount(person, other) > 0
        }.count
        parts.append("\(associations) 个关联")
        return parts.joined(separator: " · ")
    }

    // MARK: - 图数据

    private var selectedPerson: Person? {
        guard let id = selectedID else { return nil }
        return persons.first { $0.id == id }
    }

    /// 经过搜索 + 关系筛选后的可见人物集合。
    private var visiblePersons: [Person] {
        persons.filter { p in
            let matchesSearch = searchText.isBlank ||
                p.name.localizedCaseInsensitiveContains(searchText)
            let matchesRel = relationshipFilter == .all ||
                p.tags.contains { $0.name == relationshipFilter.rawValue }
            return matchesSearch && matchesRel
        }
    }

    private var nodes: [GraphNode] {
        let me = GraphNode(id: meID, nx: 0, ny: 0, isMe: true, label: "我",
                           avatarData: nil, degree: visiblePersons.count)
        let n = max(visiblePersons.count, 1)
        let arr = visiblePersons.enumerated().map { i, p in
            let angle = Double(i) / Double(n) * 2 * .pi - .pi / 2
            let deg = degree(for: p)
            let r = 0.7 + min(CGFloat(deg), 6) * 0.035
            return GraphNode(id: p.id,
                             nx: CGFloat(cos(angle)) * r,
                             ny: CGFloat(sin(angle)) * r,
                             isMe: false,
                             label: p.name,
                             avatarData: p.avatarData,
                             degree: deg)
        }
        return [me] + arr
    }

    /// 带关系标签的连线：me→person 标签取该人首个标签，person→person 标签取共享标签。
    private var labeledEdges: [(from: UUID, to: UUID, weight: Double, label: String)] {
        var result: [(UUID, UUID, Double, String)] = []
        for p in visiblePersons {
            let w = min(Double(p.tags.count + min(p.images.count, 5)) / 8, 1)
            let label = p.tags.first?.name ?? ""
            result.append((meID, p.id, w, label))
        }
        for i in 0..<visiblePersons.count {
            for j in (i + 1)..<visiblePersons.count {
                let shared = sharedTagCount(visiblePersons[i], visiblePersons[j])
                if shared > 0 {
                    let name = Set(visiblePersons[i].tags.map { $0.name })
                        .intersection(visiblePersons[j].tags.map { $0.name })
                        .first ?? ""
                    result.append((visiblePersons[i].id, visiblePersons[j].id, min(Double(shared) / 3, 1), name))
                }
            }
        }
        return result
    }

    private var relationCount: Int {
        labeledEdges.count
    }

    private func degree(for p: Person) -> Int {
        var conn = 0
        for other in visiblePersons where other.id != p.id {
            if sharedTagCount(p, other) > 0 { conn += 1 }
        }
        return conn + p.tags.count + min(p.images.count, 5)
    }

    private func sharedTagCount(_ a: Person, _ b: Person) -> Int {
        let sa = Set(a.tags.map { $0.name })
        let sb = Set(b.tags.map { $0.name })
        return sa.intersection(sb).count
    }

    /// 关系标签配色：同事→主色蓝、家人→橙、大学同学→绿，其余按姓名哈希。
    private func colorForTag(_ name: String) -> Color {
        switch name {
        case "同事": return Color(red: 0, green: 0.4, blue: 0.8)
        case "家人": return Color(red: 1, green: 0.62, blue: 0.04)
        case "大学同学": return Color(red: 0.20, green: 0.78, blue: 0.35)
        default: return AvatarPalette.color(for: name)
        }
    }

    private func runInsight(for person: Person) async {
        guard !isAnalyzing else { return }
        isAnalyzing = true
        insightError = nil
        insightText = ""
        do {
            let neighbors = persons.filter { other in
                other.id != person.id && sharedTagCount(person, other) > 0
            }
            let focus = [person] + neighbors
            let lines = focus.map { p in
                let tags = p.tags.map { $0.name }.joined(separator: "、")
                return "· \(p.name)｜来源：\(p.sourceType.displayName)｜标签：\(tags.isEmpty ? "无" : tags)"
            }.joined(separator: "\n")
            let prompt = """
            以下是我人脉库中的部分人物：
            \(lines)

            请分析「\(person.name)」与这些人的关系，并给出自然、可执行的维系或加深关系的建议。用中文，简洁有条理。
            """
            insightText = try await env.aiService.analyzeText(prompt, instruction: nil)
        } catch {
            insightError = "AI 分析失败：\(error.localizedDescription)"
        }
        isAnalyzing = false
    }
}

#Preview {
    NavigationStack { RelationshipGraphView().modelContainer(.preview) }
}
