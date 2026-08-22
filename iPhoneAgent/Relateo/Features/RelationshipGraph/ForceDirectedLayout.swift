// ForceDirectedLayout.swift
// 关系图谱的力导向布局（hub-centric Fruchterman-Reingold 变体）。
//
// 目标形态：真正的「人际关系网络图」——
//   - 同框越多的人（加权度数越高）越靠近中心，是网络的枢纽；
//   - 只和个别人有关系的松散节点散布在四周外围；
//   - 有关系的两人之间由"弹簧"拉到合适的距离（关系越强距离越短）。
//
// 旧版问题：两两斥力作用于全部节点对且无截止距离，合力把所有节点推到画布边界，
// 弹簧根本拉不住，最终所有人贴边排成"方形圈"，完全不像网络图。
//
// 本版三处关键修正：
//   1. 向日葵（phyllotaxis）初始化：按加权度数排序，枢纽放中心、长尾放外圈，
//      从一开始就具备"中心-外围"拓扑，收敛快且稳定；
//   2. 斥力只在近距离（< 2.4k）生效，避免全局合力把网络炸到边界；
//   3. 向心力按度数加权：枢纽被强拉向中心，叶子节点只受微弱基础引力，
//      自然停留在网络外围。
//
// 使用确定性伪随机数（固定种子），保证同一份数据每次布局结果一致，
// 避免视图刷新时节点"跳动"。

import CoreGraphics
import Foundation

enum ForceDirectedLayout {

    /// 计算节点布局。
    /// - Parameters:
    ///   - nodeIDs: 参与布局的节点 ID。
    ///   - edges: 边列表（端点 ID + 权重=同框次数，权重越大两人越近）。
    ///   - nodeWeights: 节点自身权重（如该人物出现的照片数），用于同度数时的排序微调。
    ///   - size: 画布逻辑尺寸（输出坐标以此为参考系，可再按视图缩放）。
    /// - Returns: 节点 ID -> 画布内坐标。
    static func positions(nodeIDs: [String],
                          edges: [(a: String, b: String, weight: Double)],
                          nodeWeights: [String: Double] = [:],
                          size: CGSize) -> [String: CGPoint] {
        guard !nodeIDs.isEmpty else { return [:] }
        let n = nodeIDs.count
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        guard n > 1 else { return [nodeIDs[0]: center] }

        let area = Double(size.width * size.height)
        let k = sqrt(area / Double(n)) * 0.9   // 理想间距
        let k2 = k * k

        // 确定性伪随机（mulberry32 风格），固定种子 → 稳定布局。
        var seed: UInt32 = 0x9E3779B9
        func rand() -> Double {
            seed = seed &+ 0x6D2B79F5
            var t = seed
            t = (t ^ (t >> 15)) &* (t | 1)
            t ^= t &+ (t ^ (t >> 7)) &* (t | 61)
            return Double((t ^ (t >> 14)) & 0xFFFFFFF) / Double(0xFFFFFFF)
        }

        // 索引化（避免每轮字符串哈希）。
        let index = Dictionary(uniqueKeysWithValues: nodeIDs.enumerated().map { ($1, $0) })
        let edgeList: [(Int, Int, Double)] = edges.compactMap { e in
            guard let ia = index[e.a], let ib = index[e.b], ia != ib else { return nil }
            return (ia, ib, max(1, e.weight))
        }
        let maxWeight = edgeList.map { $0.2 }.max() ?? 1

        // 加权度数：同框次数总和（枢纽性指标）。
        var degree = [Double](repeating: 0, count: n)
        for (ia, ib, w) in edgeList {
            degree[ia] += w
            degree[ib] += w
        }
        let maxDegree = degree.max() ?? 1

        // ---- 1) 向日葵初始化：枢纽在中心，长尾在外圈 ----
        // 按（加权度数降序，节点权重降序，原顺序）排序，保证确定性。
        let order = (0..<n).sorted { i, j in
            if degree[i] != degree[j] { return degree[i] > degree[j] }
            let wi = nodeWeights[nodeIDs[i]] ?? 0
            let wj = nodeWeights[nodeIDs[j]] ?? 0
            if wi != wj { return wi > wj }
            return i < j
        }
        var points = [CGPoint](repeating: center, count: n)
        let maxR = 0.42 * Double(min(size.width, size.height))
        let goldenAngle = 2.399963229728653  // 黄金角（弧度），向日葵种子的发散角
        for (rank, i) in order.enumerated() {
            if rank == 0 {
                points[i] = center   // 最大枢纽居中
                continue
            }
            let t = Double(rank) / Double(max(n - 1, 1))
            let radius = maxR * sqrt(t) * (0.92 + rand() * 0.16)
            let angle = Double(rank) * goldenAngle + (rand() - 0.5) * 0.35
            points[i] = CGPoint(
                x: center.x + CGFloat(radius * cos(angle)),
                y: center.y + CGFloat(radius * sin(angle))
            )
        }

        // ---- 2) 力导向迭代 ----
        let iterations = 320
        let cutoff = 2.4 * k                    // 斥力作用半径（超过则忽略，防止整体外爆）
        var temperature = Double(min(size.width, size.height)) * 0.10
        let minTemp = 0.5

        for iter in 0..<iterations {
            var dispX = [Double](repeating: 0, count: n)
            var dispY = [Double](repeating: 0, count: n)

            // 2.1 近距离斥力：F = k²/d，仅作用于 d < cutoff 的节点对。
            for i in 0..<n {
                for j in (i + 1)..<n {
                    let dx = Double(points[i].x - points[j].x)
                    let dy = Double(points[i].y - points[j].y)
                    let dSq = max(dx * dx + dy * dy, 16.0)
                    let d = sqrt(dSq)
                    guard d < cutoff else { continue }
                    let force = k2 / d
                    let fx = force * dx / d
                    let fy = force * dy / d
                    dispX[i] += fx; dispY[i] += fy
                    dispX[j] -= fx; dispY[j] -= fy
                }
            }

            // 2.2 边弹簧：把有关系的两人拉向"理想距离"。
            //     关系越强（同框越多）理想距离越短，弹簧越硬。
            for (ia, ib, w) in edgeList {
                let dx = Double(points[ia].x - points[ib].x)
                let dy = Double(points[ia].y - points[ib].y)
                let d = max(sqrt(dx * dx + dy * dy), 1.0)
                let wNorm = min(w / max(maxWeight, 1), 1.0)
                let restLen = k * (1.6 - 0.7 * wNorm)
                let springK = 0.10 * (0.6 + 0.4 * wNorm)
                let force = springK * (d - restLen)
                let fx = force * dx / d
                let fy = force * dy / d
                dispX[ia] -= fx; dispY[ia] -= fy
                dispX[ib] += fx; dispY[ib] += fy
            }

            // 2.3 向心力（按度数加权）：枢纽强拉向中心，叶子只受基础微引力 → 停留外围。
            for i in 0..<n {
                let degNorm = degree[i] / max(maxDegree, 1)
                let pull = 0.012 + 0.055 * degNorm
                dispX[i] += Double(center.x - points[i].x) * pull
                dispY[i] += Double(center.y - points[i].y) * pull
            }

            // 2.4 限步长位移 + 软边界。
            let margin = 26.0
            for i in 0..<n {
                let d = max(sqrt(dispX[i] * dispX[i] + dispY[i] * dispY[i]), 0.01)
                let step = min(d, temperature)
                let nx = Double(points[i].x) + dispX[i] / d * step
                let ny = Double(points[i].y) + dispY[i] / d * step
                points[i].x = CGFloat(min(max(nx, margin), Double(size.width) - margin))
                points[i].y = CGFloat(min(max(ny, margin), Double(size.height) - margin))
            }

            // 模拟退火：温度线性衰减到下限。
            temperature = max(temperature * (1.0 - Double(iter) / Double(iterations)), minTemp)
        }

        var result: [String: CGPoint] = [:]
        for (i, id) in nodeIDs.enumerated() {
            result[id] = points[i]
        }
        return result
    }
}
