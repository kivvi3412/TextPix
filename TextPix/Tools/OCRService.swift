//
//  OCRService.swift
//  TextPix
//
//  Created by Trae AI on 2025/5/2.
//

import Foundation
import SwiftUI

@MainActor
class OCRService {
    private let gptManager = GPTImageRequestManager()
    private let appState = AppState.shared

    func performOCR(on image: NSImage) async {
        appState.markdownText = "正在识别中..."
        appState.isProcessing = true
        appState.selectedTab = 0

        defer {
            appState.isProcessing = false
        }

        let config = GPTImageRequestManager.RequestConfig(
            endpoint: appState.endpoint,
            apiKey: appState.apiKey,
            model: appState.model,
            systemPrompt: appState.systemPrompt,
            inferenceEnabled: appState.inferenceEnabled,
            inferenceLevel: appState.inferenceLevel,
            customInferenceLevel: appState.customInferenceLevel
        )

        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            let message = "无法读取截图图像数据"
            appState.markdownText = "错误: \(message)"
            NotificationManager.shared.sendOCRResult(success: false, errorMessage: message)
            return
        }

        do {
            let content = try await gptManager.requestCompletion(cgImage: cgImage, config: config)
            try Task.checkCancellation()

            appState.markdownText = content
            NotificationManager.shared.sendOCRResult(success: true)

            if appState.autoCopy {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(content, forType: .string)
            }
        } catch is CancellationError {
            return
        } catch {
            if let urlError = error as? URLError, urlError.code == .cancelled {
                return
            }
            appState.markdownText = "错误: \(error.localizedDescription)"
            NotificationManager.shared.sendOCRResult(success: false, errorMessage: error.localizedDescription)
        }
    }
}
