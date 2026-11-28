//
//  TextPixApp.swift
//  TextPix
//
//  Created by HAIRONG ZHU on 2025/4/29.
//

import SwiftUI
import KeyboardShortcuts
import UserNotifications

@main
struct TextPixApp: App {
    private let screenshotManager = ScreenshotManager()
    private let keyboardManager: KeyboardManager
    
    init() {
        _ = AppState.shared
        keyboardManager = KeyboardManager(screenshotManager: screenshotManager)
        _ = NotificationManager.shared
    }
    
    var body: some Scene {
        MenuBarExtra("TextPix", systemImage: "text.viewfinder") {
            MainTabView()
                .frame(width: 640, height: 520)
        }
        .menuBarExtraStyle(.window)
    }
}
