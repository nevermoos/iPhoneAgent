// iPhoneAgent · Model Layer
// 可选的远程回退客户端（默认关闭）。当本地模型不可用时，可作为混合方案的
// 连接池 / 超时管理参考实现。纯 URLSession，无第三方依赖。

import Foundation

struct RemoteAPIClient {
    let baseURL: URL
    var isEnabled: Bool = false
    private let session: URLSession

    init(baseURL: URL = URL(string: "https://api.example.com/v1/chat")!, session: URLSession? = nil) {
        self.baseURL = baseURL
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 120
        self.session = session ?? URLSession(configuration: cfg)
    }

    /// 与 LocalModelEngine.generate 同签名的远程回退（未遵循协议，按需启用）。
    func generate(messages: [ModelMessage], config: ModelConfig) -> AsyncThrowingStream<ModelChunk, Error> {
        AsyncThrowingStream { continuation in
            guard isEnabled else {
                continuation.finish(throwing: AgentError.engineUnavailable("远程回退客户端未启用"))
                return
            }
            Task {
                do {
                    var req = URLRequest(url: baseURL)
                    req.httpMethod = "POST"
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    let body: [String: Any] = [
                        "messages": messages.map { ["role": $0.role.rawValue, "content": $0.content] },
                        "max_tokens": config.maxTokens,
                        "temperature": config.temperature
                    ]
                    req.httpBody = try JSONSerialization.data(withJSONObject: body)
                    let (data, _) = try await session.data(for: req)
                    if let text = String(data: data, encoding: .utf8) {
                        continuation.yield(.text(text))
                    }
                    continuation.yield(.done)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}
