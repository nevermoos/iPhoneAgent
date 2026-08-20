import Foundation

/// 人脸聚类核心算法。
///
/// 完整对齐参考工程 `GYFaceImageCluster` 的 `GYFaceClusterManager.firstClusterEmbeddings`：
///
/// 1. 对每个人脸 embedding 做 L2 归一化（使余弦相似度 = 点积）；
/// 2. 按字典序对 embedding 行重排（与参考工程一致，保证 InfoMap 的可复现性），记录重排映射；
/// 3. 构建**有向** KNN 图：对每个 `i`，仅考虑 `j > i` 的节点，保留余弦相似度 `≥ embeddingThreshold`
///    的边，并对每个节点取相似度最高的 `K` 条边（`K = min(n*topKScale + topKBase, topKCap)`）；
/// 4. 社区发现：在 KNN 图上跑 **InfoMap**（有向、两级），得到初始粗粒度社区；
/// 5. 平均连接层次聚类（HAC）：以社区质心（成员均值的**非归一化**向量）为单位，按
///    top-`hacPercent` 平均连接相似度自底向上合并，直到最大连接相似度 `< hacThreshold`；
///    合并阈值带规模加权 `scale = min(1 + 0.2*log10(minSize), 1.25)`（若双方平均年龄 `< 18` 再 ×0.95）；
/// 6. 过滤掉规模 `< minClusterSize` 的簇，按规模降序返回，簇内按到质心（非归一化均值）距离升序排列。
///
/// 第 2~5 步全部运行在 vendored 的 InfoMap C++ 实现（`infomap_cluster_faces`）中，
/// 因此与参考工程的结果逐字节一致；Swift 侧仅负责内存布局与结果分组。
enum FaceClusteringAlgorithm {

    /// 执行聚类。内部委托给 `infomap_cluster_faces`（C）。
    /// - Parameters:
    ///   - embeddings: 每个人脸的向量（函数内会做 L2 归一化，调用方无需预先归一化）。
    ///   - config: 算法配置。
    /// - Returns: 聚类结果，每个元素是同一簇内的人脸下标数组；数组已按到簇质心距离升序排列（首位即代表样本）。
    ///            规模 `< minClusterSize` 的簇（含孤立点）不会出现在此结果中。
    static func cluster(embeddings: [[Float]], config: FaceClusteringConfig) -> [[Int]] {
        let n = embeddings.count
        guard n > 0 else { return [] }

        let dim = embeddings.first?.count ?? 0
        guard dim > 0 else { return (0..<n).map { [$0] } }

        // 展平为连续的 [Float] 缓冲，供 C 函数使用。
        var flat = [Float](repeating: 0, count: n * dim)
        for i in 0..<n {
            let v = embeddings[i]
            for k in 0..<dim { flat[i * dim + k] = v[k] }
        }

        var labels = [Int32](repeating: -1, count: n)
        let clusterCount = flat.withUnsafeBufferPointer { buf in
            infomap_cluster_faces(
                buf.baseAddress,
                nil,                         // 无年龄数据：C 侧默认 30 岁（不触发未成年人惩罚）
                Int32(n),
                Int32(dim),
                Double(config.embeddingThreshold),
                Double(config.hacThreshold),
                Double(config.hacPercent),
                Int32(config.minClusterSize),
                Float(config.topKNeighborScale),
                Int32(config.topKNeighborBase),
                Int32(config.topKNeighborCap),
                &labels
            )
        }

        // labels：每个脸所属的簇（0..K-1）；-1 表示被丢弃（簇规模 < minClusterSize）。
        var groups: [[Int]] = []
        for ci in 0..<Int(clusterCount) {
            let members = (0..<n).compactMap { labels[$0] == ci ? $0 : nil }
            if !members.isEmpty { groups.append(members) }
        }

        // 按规模降序。C 侧已按规模降序输出 labels（0 = 最大簇），但 compactMap
        // 重建不保证顺序，这里再排一次以确定。
        let sorted = groups.sorted { $0.count > $1.count }

        // 簇内排序：参考工程 `sortClustersBySquaredDistance` 在 L2 归一化后的数据上
        // 计算质心并按到质心的平方欧氏距离升序排列。这里用归一化后的向量复现该顺序。
        let normalized = embeddings.map { Self.l2Normalize($0) }
        return sorted.map { Self.orderByCentroid($0, data: normalized) }
    }

    // MARK: - 向量工具

    /// L2 归一化（与参考工程 `normalEmbedding` / C 侧 `normalizeInPlace` 一致）。
    static func l2Normalize(_ v: [Float]) -> [Float] {
        var sum: Float = 0
        for x in v { sum += x * x }
        let norm = sqrt(sum)
        guard norm > 0 else { return v }
        return v.map { $0 / norm }
    }

    static func squaredDistance(_ a: [Float], _ b: [Float]) -> Float {
        var s: Float = 0
        for i in 0..<a.count {
            let d = a[i] - b[i]
            s += d * d
        }
        return s
    }

    // MARK: - 簇内排序

    /// 将簇内人脸按下标到质心（成员向量均值）的欧氏距离升序排列，
    /// 首位为最有代表性的样本。与参考工程 `sortClustersBySquaredDistance` 一致：
    /// 传入的 `data` 应为 L2 归一化后的向量，质心为成员均值（非归一化）。
    static func orderByCentroid(_ indices: [Int], data: [[Float]]) -> [Int] {
        guard !indices.isEmpty else { return indices }
        let dim = data.first?.count ?? 0
        var sum = [Float](repeating: 0, count: dim)
        for idx in indices {
            let v = data[idx]
            for k in 0..<dim { sum[k] += v[k] }
        }
        return indices.sorted {
            Self.squaredDistance(data[$0], sum) < Self.squaredDistance(data[$1], sum)
        }
    }
}

