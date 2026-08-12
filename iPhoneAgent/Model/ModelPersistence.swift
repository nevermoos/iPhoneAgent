// iPhoneAgent · Model Layer
// 启用态与已下载元数据的 UserDefaults 编解码辅助。

import Foundation

enum ModelPersistence {
    static let enabledIDKey = "com.iphoneagent.model.enabledID"
    static let downloadedKey = "com.iphoneagent.model.downloaded"

    static func loadEnabledID(from defaults: UserDefaults) -> String? {
        defaults.string(forKey: enabledIDKey)
    }

    static func saveEnabledID(_ id: String?, to defaults: UserDefaults) {
        if let id {
            defaults.set(id, forKey: enabledIDKey)
        } else {
            defaults.removeObject(forKey: enabledIDKey)
        }
    }

    static func loadDownloaded(from defaults: UserDefaults) -> [DownloadedModel] {
        guard let data = defaults.data(forKey: downloadedKey) else { return [] }
        return (try? JSONDecoder().decode([DownloadedModel].self, from: data)) ?? []
    }

    static func saveDownloaded(_ models: [DownloadedModel], to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(models) {
            defaults.set(data, forKey: downloadedKey)
        }
    }
}
