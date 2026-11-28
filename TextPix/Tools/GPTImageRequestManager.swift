import Foundation
import AppKit

final class GPTImageRequestManager: Sendable {
    struct RequestConfig: Sendable {
        let endpoint: String
        let apiKey: String
        let model: String
        let systemPrompt: String
        let inferenceEnabled: Bool
        let inferenceLevel: String
        let customInferenceLevel: String
    }

    // 在后台线程执行图片压缩、Base64 编码和 JSON 序列化
    private func buildRequestBody(cgImage: CGImage, config: RequestConfig) throws -> Data {
        let bitmapRep = NSBitmapImageRep(cgImage: cgImage)
        guard let imageData = bitmapRep.representation(using: .jpeg, properties: [.compressionFactor: 0.7]) else {
            throw NSError(
                domain: "GPTImageRequestManager",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "无法将图片转换为base64格式"]
            )
        }
        let base64Image = imageData.base64EncodedString()

        let messages: [[String: Any]] = [
            [
                "role": "system",
                "content": config.systemPrompt
            ],
            [
                "role": "user",
                "content": [
                    [
                        "type": "image_url",
                        "image_url": [
                            "url": "data:image/jpeg;base64,\(base64Image)"
                        ]
                    ]
                ]
            ]
        ]

        var requestBody: [String: Any] = [
            "model": config.model,
            "messages": messages
        ]

        if config.inferenceEnabled {
            let inferenceLevel = config.inferenceLevel == "custom"
                ? config.customInferenceLevel.trimmingCharacters(in: .whitespacesAndNewlines)
                : config.inferenceLevel
            if !inferenceLevel.isEmpty {
                requestBody["reasoning_effort"] = inferenceLevel
            }
        }

        do {
            return try JSONSerialization.data(withJSONObject: requestBody)
        } catch {
            throw NSError(
                domain: "GPTImageRequestManager",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "请求体序列化失败"]
            )
        }
    }

    func requestCompletion(cgImage: CGImage, config: RequestConfig) async throws -> String {
        let trimmedEndpoint = config.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedEndpoint),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw NSError(
                domain: "GPTImageRequestManager",
                code: 4,
                userInfo: [NSLocalizedDescriptionKey: "无效的 API 地址: \(config.endpoint)"]
            )
        }

        let httpBody = try await Task.detached(priority: .userInitiated) { [self] in
            try buildRequestBody(cgImage: cgImage, config: config)
        }.value

        try Task.checkCancellation()

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.addValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = httpBody

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw NSError(
                domain: "GPTImageRequestManager",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "无效的HTTP响应"]
            )
        }

        if httpResponse.statusCode != 200 {
            let errorString = String(data: data, encoding: .utf8) ?? "未知错误"
            throw NSError(
                domain: "GPTImageRequestManager",
                code: httpResponse.statusCode,
                userInfo: [NSLocalizedDescriptionKey: errorString]
            )
        }

        let apiResponse = try JSONDecoder().decode(APIResponse.self, from: data)
        return apiResponse.choices.first?.message.content ?? "响应中没有内容"
    }

    struct APIResponse: Codable {
        let id: String?
        let object: String?
        let created: Int?
        let model: String?
        let choices: [Choice]
        let usage: Usage?
    }

    struct Choice: Codable {
        let index: Int
        let message: Message
        let finishReason: String?

        enum CodingKeys: String, CodingKey {
            case index
            case message
            case finishReason = "finish_reason"
        }
    }

    struct Message: Codable {
        let role: String
        let content: String
    }

    struct Usage: Codable {
        let promptTokens: Int
        let completionTokens: Int
        let totalTokens: Int

        enum CodingKeys: String, CodingKey {
            case promptTokens = "prompt_tokens"
            case completionTokens = "completion_tokens"
            case totalTokens = "total_tokens"
        }
    }
}
