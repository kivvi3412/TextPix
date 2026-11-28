//
//  ScreenshotManager.swift
//  TextPix
//
//  Created by HAIRONG ZHU on 2025/4/29.
//

import SwiftUI

@MainActor
class ScreenshotManager: ObservableObject {
    private let appState = AppState.shared
    private let ocrService = OCRService()
    private var isCapturing = false
    private var currentOCRTask: Task<Void, Never>?

    func captureWithSystemPicker() async {
        guard !isCapturing else { return }
        isCapturing = true
        defer { isCapturing = false }

        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString + ".png")

        let capturedImage: NSImage? = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let task = Process()
                task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                task.arguments = ["-i", "-x", tmp.path]

                task.terminationHandler = { _ in
                    defer { try? FileManager.default.removeItem(at: tmp) }
                    guard FileManager.default.fileExists(atPath: tmp.path),
                          let data = try? Data(contentsOf: tmp),
                          let img = NSImage(data: data) else {
                        continuation.resume(returning: nil)
                        return
                    }
                    continuation.resume(returning: img)
                }

                do {
                    try task.run()
                } catch {
                    try? FileManager.default.removeItem(at: tmp)
                    continuation.resume(returning: nil)
                }
            }
        }

        guard let img = capturedImage else { return }

        appState.screenshotImage = img
        currentOCRTask?.cancel()
        currentOCRTask = Task {
            await ocrService.performOCR(on: img)
        }
    }
}
