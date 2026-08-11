// iPhoneAgent · Business Layer
// 会话持久化：Documents/conversations/<id>.json（JSON + FileManager）。

import Foundation

final class ConversationStore {
    private let directory: URL

    init(directory: URL? = nil) {
        if let d = directory {
            self.directory = d
        } else {
            self.directory = FileManager.default
                .urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("conversations", isDirectory: true)
        }
    }

    func loadAll() throws -> [Conversation] {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return urls.compactMap { url in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(Conversation.self, from: data)
        }
    }

    func save(_ conversation: Conversation) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(conversation.id.uuidString).json")
        do {
            let data = try JSONEncoder().encode(conversation)
            try data.write(to: url, options: .atomic)
        } catch {
            throw AgentError.persistenceFailed(error.localizedDescription)
        }
    }

    func delete(_ id: UUID) throws {
        let url = directory.appendingPathComponent("\(id.uuidString).json")
        try? FileManager.default.removeItem(at: url)
    }
}
