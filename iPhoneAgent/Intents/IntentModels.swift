// iPhoneAgent · Intents Layer
// 意图层共享值类型：可在意图间传递的会话实体。

import AppIntents
import Foundation

struct SessionEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "对话")
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: LocalizedStringResource(stringLiteral: title))
    }

    var id: String
    var title: String

    init(id: String, title: String) {
        self.id = id
        self.title = title
    }

    static var defaultQuery = SessionEntityQuery()
}

struct SessionEntityQuery: EntityQuery {
    func entities(for identifiers: [SessionEntity.ID]) async throws -> [SessionEntity] {
        let convs = await MainActor.run { (try? AppEnvironment.shared.store.loadAll()) ?? [] }
        return convs
            .filter { identifiers.contains($0.id.uuidString) }
            .map { SessionEntity(id: $0.id.uuidString, title: $0.title) }
    }

    func suggestedEntities() async throws -> [SessionEntity] {
        let convs = await MainActor.run { (try? AppEnvironment.shared.store.loadAll()) ?? [] }
        return convs.map { SessionEntity(id: $0.id.uuidString, title: $0.title) }
    }
}
