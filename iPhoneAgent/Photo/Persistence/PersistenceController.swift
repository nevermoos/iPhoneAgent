// PersistenceController.swift
// CoreData 栈封装：承载端侧分析索引（特征向量、聚类归属、进度）。
// 全部写入走 performBackgroundTask，避免阻塞主线程；支持 in-memory 以便单元测试。

import CoreData

enum PersistenceError: LocalizedError {
    case modelNotFound
    case saveFailed(Error)

    var errorDescription: String? {
        switch self {
        case .modelNotFound:
            return "CoreData 数据模型未找到"
        case .saveFailed(let err):
            return "保存失败：\(err.localizedDescription)"
        }
    }
}

final class PersistenceController {

    static let shared = PersistenceController()

    let container: NSPersistentContainer

    /// 主线程上下文，仅供轻量读取。
    var viewContext: NSManagedObjectContext { container.viewContext }

    /// 是否处于 in-memory（测试）模式。
    let isInMemory: Bool

    // MARK: - 初始化

    /// - Parameter inMemory: 为 true 时数据仅存于内存，进程退出即丢弃（测试用）。
    init(inMemory: Bool = false) {
        isInMemory = inMemory
        guard let model = NSManagedObjectModel.mergedModel(from: [Bundle.main]) else {
            fatalError(PersistenceError.modelNotFound.errorDescription ?? "model not found")
        }
        container = NSPersistentContainer(name: "PhotoManager", managedObjectModel: model)
        if inMemory {
            container.persistentStoreDescriptions.first?.url = URL(fileURLWithPath: "/dev/null")
        }
        container.loadPersistentStores { _, error in
            if let error = error as NSError? {
                // 在真实设备上不应发生；记录并继续，避免崩溃。
                assertionFailure("CoreData 加载失败: \(error.localizedDescription)")
            }
        }
        container.viewContext.automaticallyMergesChangesFromParent = true
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
    }

    // MARK: - 后台写入

    /// 在私有上下文执行写操作，结束后自动保存。
    /// - Parameter block: 接收后台上下文，在其中创建/修改托管对象。
    func performBackgroundTask(_ block: @escaping (NSManagedObjectContext) throws -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            container.performBackgroundTask { context in
                context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
                do {
                    try block(context)
                    if context.hasChanges {
                        try context.save()
                    }
                    continuation.resume()
                } catch {
                    context.rollback()
                    continuation.resume(throwing: PersistenceError.saveFailed(error))
                }
            }
        }
    }

    /// 批量写入（用于聚类结果落盘），同样在私有上下文完成。
    func performBackgroundBatch(_ block: @escaping (NSManagedObjectContext) throws -> Void) async throws {
        try await performBackgroundTask(block)
    }

    /// 在私有上下文执行只读查询并返回结果（无变更不保存）。
    func performBackgroundRead<T>(_ block: @escaping (NSManagedObjectContext) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
            container.performBackgroundTask { context in
                do {
                    let result = try block(context)
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - 轻量读取

    /// 在主上下文同步读取（仅小结果集）。
    func fetch<T: NSFetchRequestResult>(_ request: NSFetchRequest<T>) throws -> [T] {
        try viewContext.fetch(request)
    }
}
