// ForceDirectedLayout.swift
// 关系图谱的力导向布局（简化版 Fruchterman-Reingold）。
//
// 节点间既有相互排斥（防止重叠），又通过边弹簧相互吸引（有关系的人靠近），
// 外加轻微向心力把整张网拉回画布中心。迭代若干轮后收敛为稳定网状结构。
//
// 使用确定性伪随机数（固定种子），保证同一份数据每次布局结果一致，
// 避免视图刷新时节点"跳动"。

import CoreGraphics
import Foundation

enum ForceDirectedLayout {

    /// 计算节点布局。
    /// - Parameters:
    ///   - nodeIDs: 参与布局的节点 ID。
    ///   - edges: 边列表（端点 ID + 权重，权重越大弹簧越强、两节点越近）。
    ///   - size: 画布逻辑尺寸（输出坐标以此为参考系，可再按视图缩放）。
    /// - Returns: 节点 ID -> 画布内坐标。
    static func positions(nodeIDs: [String],
                          edges: [(a: String, b: String, weight: Double)],
                          size: CGSize) -> [String: CGPoint] {
        guard !nodeIDs.isEmpty else { return [:] }
        let n = nodeIDs.count
        guard n > 1 else { return [nodeIDs[0]: CGPoint(x: size.width / 2, y: size.height / 2)] }

        // 理想边长：画布越大气越长；节点越多越紧凑。
        let area = Double(size.width * size.height)
        let k = sqrt(area / Double(n))          // 理想间距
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

        // 初始：圆形分布（带轻微扰动，打破对称）。
        let radius = min(size.width, size.height) * 0.36
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        var pos: [String: CGPoint] = [:]
        for (i, id) in nodeIDs.enumerated() {
            let angle = Double(i) / Double(n) * 2 * .pi
            let jitter = 1.0 + (rand() - 0.5) * 0.3
            pos[id] = CGPoint(
                x: center.x + radius * jitter * CGFloat(cos(angle)),
                y: center.y + radius * jitter * CGFloat(sin(angle))
            )
        }

        // 索引化（避免每轮字符串哈希）。
        let index = Dictionary(uniqueKeysWithValues: nodeIDs.enumerated().map { ($1, $0) })
        var points: [CGPoint] = nodeIDs.map { pos[$0] ?? center }
        let edgeList: [(Int, Int, Double)] = edges.compactMap { e in
            guard let ia = index[e.a], let ib = index[e.b], ia != ib else { return nil }
            return (ia, ib, max(1, e.weight))
        }

        // 边度数（度数高的节点更"重要"，加一点中心偏置）。
        var degree = [Double](repeating: 0, count: n)
        for (ia, ib, w) in edgeList {
            degree[ia] += w
            degree[ib] += w
        }

        let iterations = 160
        var temperature = min(size.width, size.height) * 0.18   // 初始步长（模拟退火）
        let minTemp = 0.8

        for iter in 0..<iterations {
            var disp = [CGVector](repeating: CGVector(dx: 0, dy: 0), count: n)

            // 1) 两两排斥：F = k² / d。
            for i in 0..<n {
                for j in (i + 1)..<n {
                    let dx = points[i].x - points[j].x
                    let dy = points[i].y - points[j].y
                    let dSq = max(Double(dx * dx + dy * dy), 25.0)
                    let d = sqrt(dSq)
                    let force = k2 / d
                    let fx = CGFloat(force * Double(dx) / d)
                    let fy = CGFloat(force * Double(dy) / d)
                    disp[i] = CGVector(dx: disp[i].dx + fx, dy: disp[i].dy + fy)
                    disp[j] = CGVector(dx: disp[j].dx - fx, dy: disp[j].dy - fy)
                }
            }

            // 2) 边弹簧吸引：F = d² / k × min(weight, cap)。
            for (ia, ib, w) in edgeList {
                let dx = points[ia].x - points[ib].x
                let dy = points[ia].y - points[ib].y
                let d = max(sqrt(Double(dx * dx + dy * dy)), 1.0)
                // 共现权重开根号压缩：20 次同框不必比 4 次近 5 倍，避免过度收缩。
                let force = (d / k) * min(sqrt(w), 3.0) * 0.6
                let fx = CGFloat(force * Double(dx) / d)
                let fy = CGFloat(force * Double(dy) / d)
                disp[ia] = CGVector(dx: disp[ia].dx - fx, dy: disp[ia].dy - fy)
                disp[ib] = CGVector(dx: disp[ib].dx + fx, dy: disp[ib].dy + fy)
            }

            // 3) 向心力 + 高度数节点向画布中心轻微偏置。
            for i in 0..<n {
                let toCenter = CGVector(dx: center.x - points[i].x, dy: center.y - points[i].y)
                let dist = max(sqrt(Double(toCenter.dx * toCenter.dx + toCenter.dy * toCenter.dy)), 1)
                let pull = 0.012 + 0.02 * (degree[i] / max(degree.max() ?? 1, 1))
                let fx = CGFloat(Double(toCenter.dx) / dist * pull * dist)
                let fy = CGFloat(Double(toCenter.dy) / dist * pull * dist)
                disp[i] = CGVector(dx: disp[i].dx + fx, dy: disp[i].dy + fy)
            }

            // 4) 限步长位移 + 画布边界约束。
            for i in 0..<n {
                let d = max(sqrt(Double(disp[i].dx * disp[i].dx + disp[i].dy * disp[i].dy)), 0.01)
                let step = min(d, CGFloat(temperature))
                let nx = points[i].x + disp[i].dx / CGFloat(d) * step
                let ny = points[i].y + disp[i].dy / CGFloat(d) * step
                let margin = CGFloat(36)
                points[i].x = min(max(nx, margin), size.width - margin)
                points[i].y = min(max(ny, margin), size.height - margin)
            }

            // 模拟退火：温度线性衰减到下限。
            let t = Double(temperature) * (1.0 - Double(iter) / Double(iterations))
            temperature = max(CGFloat(t), minTemp)
        }

        var result: [String: CGPoint] = [:]
        for (i, id) in nodeIDs.enumerated() {
            result[id] = points[i]
        }
        return result
    }
}
