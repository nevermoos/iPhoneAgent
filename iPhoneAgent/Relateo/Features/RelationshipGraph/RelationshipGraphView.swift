// RelationshipGraphView.swift
// 关系图谱（照片同框共现网）。
//
// 数据来源：照片模块的人脸分析结果（FaceRecord）。
//   - 边 = 两个人物同框 ≥ minCoCount 张照片（出现过同框即连线）；
//   - 节点 = 至少有一条关系边的人物聚类（人脸裁切头像），大小 ∝ 该人物出现的照片数；
//   - 布局 = 力导向（hub 居中、长尾在外），网状结构；画布无背景框，直接融在页面背景上。
//
// 点击节点可查看该人物的档案（出现照片数 + 同框最多的搭档）。

import SwiftUI

struct RelationshipGraphView: View {

    // MARK: - 数据状态

    @State private var snapshot: PersonCooccurrenceSnapshot?
    @State private var positions: [String: CGPoint] = [:]
    @State private var isLoading = true
    /// 原始数据里是否有人物（区分「没分析」与「有数据但没有 ≥3 张的强同框关系」两种空态）。
    @State private var hasAnyData = false
    @State private var searchText = ""
    @State private var selectedClusterID: String?

    /// 头像加载（复用照片模块的人脸裁切：与人脉聚类结果同款视觉）。
    @StateObject private var personVM = PersonClusterViewModel(
        personRepo: AppContainer.shared.personRepo,
        photoLibrary: PhotoLibraryManager.shared
    )

    /// 布局逻辑画布尺寸（显示时按实际尺寸等比缩放居中）。
    private let layoutSize = CGSize(width: 360, height: 520)
    /// 图谱最多展示的人物数（过多会挤压重叠，按出现照片数取 Top N）。
    private let maxNodes = 60
    /// 两两同框低于该次数的人物不进图谱（当前 = 只要同框过就入网）。
    private let minCoCount = 1

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.md) {
                hero
                if isLoading {
                    ProgressView("正在生成关系网…")
                        .font(.appSubhead)
                        .foregroundStyle(Color.appTextSecondary)
                        .padding(.vertical, 60)
                } else if let snap = snapshot, !snap.nodes.isEmpty {
                    statCard(snap)
                    searchField
                    graphSection(snap)
                    if let sel = selectedNode(in: snap) {
                        profileCard(node: sel, snap: snap)
                    }
                    legendBar
                    if !snap.edges.isEmpty {
                        topPairsCard(snap)
                    }
                } else {
                    emptyState
                }
            }
            .padding(.bottom, Spacing.xl)
        }
        .background(Color.appBackground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("关系图谱")
                    .font(.appHeadline)
                    .foregroundStyle(Color.appTextPrimary)
            }
        }
        .task { await load() }
    }

    // MARK: - 加载

    private func load() async {
        await MainActor.run {
            isLoading = true
            selectedClusterID = nil
        }
        let snap = await AppContainer.shared.photoRepo.fetchCooccurrence()

        // 只保留两两同框 ≥ minCoCount 张的强关系；孤立/弱关联人物不进图。
        let strongEdges = snap.edges.filter { $0.coCount >= minCoCount }
        var strongIDs = Set<String>()
        for e in strongEdges {
            strongIDs.insert(e.clusterA)
            strongIDs.insert(e.clusterB)
        }

        // 强关系人物按出现照片数取 Top N，边只保留两端都可见的。
        let capped = Array(
            snap.nodes
                .filter { strongIDs.contains($0.clusterID) }
                .prefix(maxNodes)
        )
        let visibleIDs = Set(capped.map { $0.clusterID })
        let visibleEdges = strongEdges.filter {
            visibleIDs.contains($0.clusterA) && visibleIDs.contains($0.clusterB)
        }

        // 力导向布局在后台线程计算（几百次迭代），结果回主线程渲染。
        // nodeWeights 传「出现照片数」：同框度数相同时，照片多的人更靠中心。
        let layout = await Task.detached(priority: .userInitiated) {
            ForceDirectedLayout.positions(
                nodeIDs: capped.map { $0.clusterID },
                edges: visibleEdges.map { ($0.clusterA, $0.clusterB, Double($0.coCount)) },
                nodeWeights: Dictionary(uniqueKeysWithValues: capped.map { ($0.clusterID, Double($0.photoCount)) }),
                size: layoutSize
            )
        }.value

        await MainActor.run {
            hasAnyData = !snap.nodes.isEmpty
            snapshot = PersonCooccurrenceSnapshot(
                nodes: capped,
                edges: visibleEdges
            )
            positions = layout
            isLoading = false
        }
    }

    // MARK: - hero 头部

    private var hero: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("照片里的人，构成了你的关系网")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
            Text("两人出现在同一张照片就会连线；同框越多，连线越粗")
                .font(.appSubhead)
                .foregroundStyle(.white.opacity(0.8))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.md)
        .background(
            LinearGradient(colors: [Color.appPrimary, Color.appPrimary.opacity(0.7)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: Radius.xl, style: .continuous)
        )
        .padding(.horizontal, Spacing.md)
        .padding(.top, Spacing.sm)
    }

    // MARK: - 统计卡

    private func statCard(_ snap: PersonCooccurrenceSnapshot) -> some View {
        HStack(spacing: 0) {
            statItem(value: "\(snap.nodes.count)", label: "位人物")
            Divider().frame(height: 32)
            statItem(value: "\(snap.edges.count)", label: "组同框关系")
            Divider().frame(height: 32)
            statItem(
                value: snap.edges.first.map { "\($0.coCount) 张" } ?? "—",
                label: "最紧密同框"
            )
        }
        .padding(.vertical, Spacing.sm)
        .frame(maxWidth: .infinity)
        .background(Color.fillSecondary, in: RoundedRectangle(cornerRadius: Radius.md))
        .padding(.horizontal, Spacing.md)
    }

    private func statItem(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.appHeadline)
                .foregroundStyle(Color.appTextPrimary)
            Text(label)
                .font(.appCaption)
                .foregroundStyle(Color.appTextSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 搜索

    private var searchField: some View {
        HStack(spacing: Spacing.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.appTextSecondary)
            TextField("搜索人物", text: $searchText)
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
    }

    // MARK: - 网状图

    /// 逻辑坐标 → 显示坐标的变换（ViewBuilder 闭包内不能声明函数，用 struct 承载）。
    private struct GraphTransform {
        let scale: CGFloat
        let origin: CGPoint

        init(viewSize: CGSize, layoutSize: CGSize) {
            let s = min(viewSize.width / layoutSize.width,
                        viewSize.height / layoutSize.height)
            self.scale = s
            self.origin = CGPoint(
                x: (viewSize.width - layoutSize.width * s) / 2,
                y: (viewSize.height - layoutSize.height * s) / 2
            )
        }

        func callAsFunction(_ p: CGPoint) -> CGPoint {
            CGPoint(x: origin.x + p.x * scale, y: origin.y + p.y * scale)
        }
    }

    /// 搜索过滤后的可见节点集合（nil = 不过滤）。
    private func filteredNodeIDs(in snap: PersonCooccurrenceSnapshot) -> Set<String>? {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return nil }
        var ids = Set<String>()
        for node in snap.nodes {
            let name = node.displayName ?? "未命名人物"
            if name.localizedCaseInsensitiveContains(query) {
                ids.insert(node.clusterID)
                for e in snap.edges where e.clusterA == node.clusterID || e.clusterB == node.clusterID {
                    ids.insert(e.clusterA)
                    ids.insert(e.clusterB)
                }
            }
        }
        return ids
    }

    private func graphSection(_ snap: PersonCooccurrenceSnapshot) -> some View {
        let filteredIDs = filteredNodeIDs(in: snap)
        let visibleNodes = snap.nodes.filter { filteredIDs == nil || filteredIDs!.contains($0.clusterID) }
        let visibleEdges = snap.edges.filter { edge in
            let aIn = filteredIDs?.contains(edge.clusterA) ?? true
            let bIn = filteredIDs?.contains(edge.clusterB) ?? true
            return aIn && bIn
        }
        let selectedID = selectedClusterID

        return GeometryReader { geo in
            let tf = GraphTransform(viewSize: geo.size, layoutSize: layoutSize)
            ZStack {
                // 连线层（先画线，节点叠在线上）；无背景框，直接融在页面背景上。
                edgeLayer(visibleEdges: visibleEdges, selectedID: selectedID, tf: tf)

                // 节点层
                ForEach(visibleNodes) { node in
                    if let p = positions[node.clusterID] {
                        nodeView(node)
                            .position(tf(p))
                    }
                }

                if visibleNodes.isEmpty && !searchText.isEmpty {
                    Text("没有匹配的人物")
                        .font(.appSubhead)
                        .foregroundStyle(Color.appTextSecondary)
                }
            }
        }
        .frame(height: 460)
        .padding(.horizontal, Spacing.md)
    }

    private func edgeLayer(visibleEdges: [PersonCooccurrenceSnapshot.Edge],
                           selectedID: String?,
                           tf: GraphTransform) -> some View {
        Canvas { ctx, _ in
            // 选中节点的邻接边高亮。
            var highlighted: Set<String> = []
            if let sel = selectedID {
                for e in visibleEdges where e.clusterA == sel || e.clusterB == sel {
                    highlighted.insert(e.id)
                }
            }
            for edge in visibleEdges {
                guard let pa = positions[edge.clusterA],
                      let pb = positions[edge.clusterB] else { continue }
                let a = tf(pa)
                let b = tf(pb)
                var path = Path()
                path.move(to: a)
                path.addLine(to: b)
                let isHot = highlighted.contains(edge.id)
                // 线宽 ∝ 同框照片数（log 压缩，防止高频搭档的线过粗）。
                let width = min(1.5 + log2(Double(max(edge.coCount, 1))) * 1.5, 7) * tf.scale
                let alpha: Double = isHot ? 0.9 : 0.3 + min(0.35, Double(edge.coCount) * 0.05)
                let color: Color = isHot ? Color.appPrimary : Color.appTextTertiary.opacity(alpha)
                ctx.stroke(path, with: .color(color), lineWidth: max(width, 1))
                // 同框次数标注：在线中点显示「共 N 次」，让两人出现在同一张照片的次数一目了然。
                if edge.coCount >= 2 {
                    let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                    let label = ctx.resolve(
                        Text("\(edge.coCount)")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(isHot ? Color.appPrimary : Color.appTextSecondary)
                    )
                    ctx.draw(label, at: mid, anchor: .center)
                }
            }
        }
    }

    /// 单个节点：人脸裁切头像（大小 ∝ 出现照片数）+ 名字。
    private func nodeView(_ node: PersonCooccurrenceSnapshot.Node) -> some View {
        let size = nodeSize(photoCount: node.photoCount)
        let isSelected = selectedClusterID == node.clusterID
        let value = clusterValue(for: node)
        return VStack(spacing: 4) {
            avatarView(value: value, size: size, isSelected: isSelected)
            nameLabel(node: node, isSelected: isSelected)
        }
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) {
                selectedClusterID = isSelected ? nil : node.clusterID
            }
        }
    }

    private func clusterValue(for node: PersonCooccurrenceSnapshot.Node) -> PersonClusterValue {
        PersonClusterValue(
            clusterID: node.clusterID,
            displayName: node.displayName,
            representativeLocalIdentifier: node.representativeLocalID,
            memberCount: node.photoCount,
            isPinned: false
        )
    }

    private func avatarView(value: PersonClusterValue,
                            size: CGFloat,
                            isSelected: Bool) -> some View {
        let ringColor: Color = isSelected ? Color.appPrimary : Color.appBackground.opacity(0.9)
        let ringWidth: CGFloat = isSelected ? 3 : 1.5
        return PersonFaceCropImage(cluster: value, vm: personVM)
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().stroke(ringColor, lineWidth: ringWidth))
            .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
    }

    private func nameLabel(node: PersonCooccurrenceSnapshot.Node, isSelected: Bool) -> some View {
        let color: Color = isSelected ? Color.appTextPrimary : Color.appTextSecondary
        let weight: Font.Weight = isSelected ? .bold : .medium
        return Text(node.displayName ?? "未命名")
            .font(.system(size: 11, weight: weight))
            .foregroundStyle(color)
            .lineLimit(1)
            .frame(maxWidth: 68)
    }

    /// 头像大小：44pt 起，出现照片数每翻倍 +6pt，上限 84pt（既体现热度又不遮挡）。
    private func nodeSize(photoCount: Int) -> CGFloat {
        let growth = log2(Double(max(photoCount, 1))) * 6
        return min(44 + growth, 84)
    }

    // MARK: - 选中人物档案卡

    private func selectedNode(in snap: PersonCooccurrenceSnapshot) -> PersonCooccurrenceSnapshot.Node? {
        snap.nodes.first { $0.clusterID == selectedClusterID }
    }

    /// 该人物的同框搭档（按同框次数降序，Top N）。
    private func topPartners(of node: PersonCooccurrenceSnapshot.Node,
                             in snap: PersonCooccurrenceSnapshot,
                             limit: Int = 3) -> [(node: PersonCooccurrenceSnapshot.Node, count: Int)] {
        let myEdges = snap.edges.filter {
            $0.clusterA == node.clusterID || $0.clusterB == node.clusterID
        }
        let nodeByID: [String: PersonCooccurrenceSnapshot.Node] = {
            var d: [String: PersonCooccurrenceSnapshot.Node] = [:]
            for n in snap.nodes { d[n.clusterID] = n }
            return d
        }()
        var pairs: [(node: PersonCooccurrenceSnapshot.Node, count: Int)] = []
        for e in myEdges {
            let otherID = (e.clusterA == node.clusterID) ? e.clusterB : e.clusterA
            if let partner = nodeByID[otherID] {
                pairs.append((partner, e.coCount))
            }
        }
        pairs.sort { $0.count > $1.count }
        return Array(pairs.prefix(limit))
    }

    private func profileCard(node: PersonCooccurrenceSnapshot.Node,
                             snap: PersonCooccurrenceSnapshot) -> some View {
        let partners = topPartners(of: node, in: snap)

        return VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                Text(node.displayName ?? "未命名人物")
                    .font(.appHeadline)
                    .foregroundStyle(Color.appTextPrimary)
                Spacer()
                Text("出现在 \(node.photoCount) 张照片")
                    .font(.appCaption)
                    .foregroundStyle(Color.appTextSecondary)
            }

            if partners.isEmpty {
                Text("暂无同框合影——这位人物还没有和其他人出现在同一张照片里")
                    .font(.appSubhead)
                    .foregroundStyle(Color.appTextSecondary)
            } else {
                VStack(spacing: Spacing.xs) {
                    ForEach(Array(partners), id: \.node.clusterID) { partner, count in
                        HStack(spacing: Spacing.sm) {
                            Circle()
                                .fill(Color.appPrimary.opacity(0.8))
                                .frame(width: 8, height: 8)
                            Text(partner.displayName ?? "未命名")
                                .font(.appSubhead)
                                .foregroundStyle(Color.appTextPrimary)
                            Spacer()
                            Text("同框 \(count) 张")
                                .font(.appCaption)
                                .foregroundStyle(Color.appTextSecondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .padding(Spacing.md)
        .background(Color.fillSecondary, in: RoundedRectangle(cornerRadius: Radius.md))
        .padding(.horizontal, Spacing.md)
    }

    // MARK: - 图例

    private var legendBar: some View {
        HStack(spacing: Spacing.lg) {
            HStack(spacing: 6) {
                // 线宽示意
                VStack(spacing: 3) {
                    Capsule().fill(Color.appTextTertiary.opacity(0.35)).frame(width: 22, height: 1.5)
                    Capsule().fill(Color.appTextTertiary.opacity(0.6)).frame(width: 22, height: 4)
                }
                Text("连线粗细 = 同框次数")
                    .font(.appCaption)
                    .foregroundStyle(Color.appTextSecondary)
            }
            HStack(spacing: 6) {
                // 头像大小示意
                HStack(spacing: -4) {
                    Circle().fill(Color.appPrimary.opacity(0.35)).frame(width: 22, height: 22)
                    Circle().fill(Color.appPrimary.opacity(0.65)).frame(width: 15, height: 15)
                    Circle().fill(Color.appPrimary).frame(width: 10, height: 10)
                }
                .frame(width: 22, alignment: .center)
                Text("头像大小 = 出现次数")
                    .font(.appCaption)
                    .foregroundStyle(Color.appTextSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Spacing.md)
    }

    // MARK: - 关系强度榜

    /// 按同框次数降序列出最紧密的搭档对，直接展示「两人共出现在多少张照片」。
    private func topPairsCard(_ snap: PersonCooccurrenceSnapshot) -> some View {
        let top = snap.edges
            .sorted { $0.coCount > $1.coCount }
            .prefix(8)
        let nodeByID = Dictionary(uniqueKeysWithValues: snap.nodes.map { ($0.clusterID, $0) })
        return VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                Text("关系强度榜")
                    .font(.appHeadline)
                    .foregroundStyle(Color.appTextPrimary)
                Spacer()
                Text("同框最多的搭档")
                    .font(.appCaption)
                    .foregroundStyle(Color.appTextSecondary)
            }
            VStack(spacing: Spacing.xs) {
                ForEach(Array(top.enumerated()), id: \.offset) { _, edge in
                    HStack(spacing: Spacing.sm) {
                        Text("\(nodeByID[edge.clusterA]?.displayName ?? "未命名") · \(nodeByID[edge.clusterB]?.displayName ?? "未命名")")
                            .font(.appSubhead)
                            .foregroundStyle(Color.appTextPrimary)
                        Spacer()
                        Text("共 \(edge.coCount) 张")
                            .font(.appCaption)
                            .foregroundStyle(Color.appTextSecondary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(Spacing.md)
        .background(Color.fillSecondary, in: RoundedRectangle(cornerRadius: Radius.md))
        .padding(.horizontal, Spacing.md)
    }

    // MARK: - 空态

    private var emptyState: some View {
        VStack(spacing: Spacing.sm) {
            Image(systemName: "person.2.slash")
                .font(.system(size: 40))
                .foregroundStyle(Color.appTextTertiary)
            if hasAnyData {
                Text("还没有人同框出现过")
                    .font(.appHeadline)
                    .foregroundStyle(Color.appTextPrimary)
                Text("目前识别出的人物都单独出现在各自的照片里，\n两位人物出现在同一张照片后会自动入网连线")
                    .font(.appSubhead)
                    .foregroundStyle(Color.appTextSecondary)
                    .multilineTextAlignment(.center)
            } else {
                Text("还没有人物关系数据")
                    .font(.appHeadline)
                    .foregroundStyle(Color.appTextPrimary)
                Text("先到「照片」页面右上角开始分析相册，\n识别出人物后这里会自动生成关系网")
                    .font(.appSubhead)
                    .foregroundStyle(Color.appTextSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.vertical, 60)
    }
}

#Preview("空态") {
    NavigationStack { RelationshipGraphView() }
}
