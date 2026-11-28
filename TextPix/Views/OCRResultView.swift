//
//  MarkDownDisplay.swift
//  TextPix
//
//  Created by HAIRONG ZHU on 2025/5/1.
//

import SwiftUI
import WebKit
import AppKit

struct OCRResultView: View {
    @ObservedObject private var appState = AppState.shared
    @State private var isWindowVisible = false

    var body: some View {
        VStack(spacing: 8) {
            MarkdownLatexView(
                markdownText: appState.markdownText,
                isVisible: isWindowVisible
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .border(Color.gray.opacity(0.3))
            .padding(.horizontal)

            Divider()

            TextEditor(text: $appState.markdownText)
                .font(.system(size: 14, design: .monospaced))
                .padding(4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .border(Color.gray.opacity(0.3))
                .padding(.horizontal)

            Button("Copy to Clipboard") {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(appState.markdownText, forType: .string)
            }
            .padding(.bottom, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WindowVisibilityObserver(isVisible: $isWindowVisible))
        .overlay {
            if appState.isProcessing {
                ZStack {
                    Color(nsColor: .windowBackgroundColor).opacity(0.85)
                    if isWindowVisible {
                        VStack(spacing: 12) {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle())
                                .scaleEffect(1.5)
                            Text("正在识别中...")
                                .font(.headline)
                        }
                    }
                }
            }
        }
    }

    private struct WindowVisibilityObserver: NSViewRepresentable {
        @Binding var isVisible: Bool

        func makeNSView(context: Context) -> ObserverView {
            let view = ObserverView()
            view.onVisibilityChange = { visible in
                if isVisible != visible {
                    isVisible = visible
                }
            }
            return view
        }

        func updateNSView(_ nsView: ObserverView, context: Context) {
            nsView.onVisibilityChange = { visible in
                if isVisible != visible {
                    isVisible = visible
                }
            }
        }

        static func dismantleNSView(_ nsView: ObserverView, coordinator: ()) {
            nsView.cleanup()
        }

        final class ObserverView: NSView {
            var onVisibilityChange: ((Bool) -> Void)?
            private var visibilityObservation: NSKeyValueObservation?
            private var closeObserver: NSObjectProtocol?
            private var lastReportedVisibility: Bool?

            override func viewDidMoveToWindow() {
                super.viewDidMoveToWindow()
                cleanup()

                guard let window = window else {
                    reportVisibility(false)
                    return
                }

                visibilityObservation = window.observe(\.isVisible, options: [.initial, .new]) { [weak self] win, _ in
                    self?.reportVisibility(win.isVisible)
                }

                closeObserver = NotificationCenter.default.addObserver(
                    forName: NSWindow.willCloseNotification,
                    object: window,
                    queue: .main
                ) { [weak self] _ in
                    self?.reportVisibility(false)
                }
            }

            private func reportVisibility(_ visible: Bool) {
                guard lastReportedVisibility != visible else { return }
                lastReportedVisibility = visible
                DispatchQueue.main.async { [weak self] in
                    self?.onVisibilityChange?(visible)
                }
            }

            func cleanup() {
                visibilityObservation?.invalidate()
                visibilityObservation = nil
                if let closeObserver = closeObserver {
                    NotificationCenter.default.removeObserver(closeObserver)
                    self.closeObserver = nil
                }
            }

            deinit {
                cleanup()
            }
        }
    }

    struct MarkdownLatexView: NSViewRepresentable {
        let markdownText: String
        let isVisible: Bool

        func makeNSView(context: Context) -> WKWebView {
            let configuration = WKWebViewConfiguration()
            let webpagePreferences = WKWebpagePreferences()
            webpagePreferences.allowsContentJavaScript = true
            configuration.defaultWebpagePreferences = webpagePreferences

            let webView = WKWebView(frame: .zero, configuration: configuration)
            webView.navigationDelegate = context.coordinator
            webView.setValue(false, forKey: "drawsBackground")

            loadLocalTemplate(webView: webView)
            return webView
        }

        func updateNSView(_ webView: WKWebView, context: Context) {
            let coordinator = context.coordinator
            coordinator.parent = self

            guard isVisible else {
                coordinator.cancelPendingUpdate()
                return
            }

            guard coordinator.isHTMLLoaded else { return }
            guard coordinator.lastRenderedMarkdown != markdownText else { return }

            coordinator.scheduleRender(in: webView, markdown: markdownText)
        }

        static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
            coordinator.cancelPendingUpdate()
            webView.navigationDelegate = nil
            webView.stopLoading()
        }

        private func loadLocalTemplate(webView: WKWebView) {
            guard let templateURL = Bundle.main.url(forResource: "ocr_template", withExtension: "html"),
                  let resourceURL = Bundle.main.resourceURL else {
                return
            }
            webView.loadFileURL(templateURL, allowingReadAccessTo: resourceURL)
        }

        fileprivate func applyMarkdownContent(_ markdown: String, to webView: WKWebView) {
            guard let data = markdown.data(using: .utf8) else { return }
            let base64String = data.base64EncodedString()
            let script = "window.updateContent('\(base64String)');"
            webView.evaluateJavaScript(script) { _, error in
                if let error = error {
                    print("JS Error: \(error.localizedDescription)")
                }
            }
        }

        func makeCoordinator() -> Coordinator {
            Coordinator(self)
        }

        final class Coordinator: NSObject, WKNavigationDelegate {
            var parent: MarkdownLatexView
            var isHTMLLoaded = false
            var lastRenderedMarkdown: String?
            private var pendingWorkItem: DispatchWorkItem?

            init(_ parent: MarkdownLatexView) {
                self.parent = parent
            }

            func cancelPendingUpdate() {
                pendingWorkItem?.cancel()
                pendingWorkItem = nil
            }

            func scheduleRender(in webView: WKWebView, markdown: String) {
                cancelPendingUpdate()

                let isFirstRender = (lastRenderedMarkdown == nil)
                if isFirstRender {
                    lastRenderedMarkdown = markdown
                    parent.applyMarkdownContent(markdown, to: webView)
                    return
                }

                let workItem = DispatchWorkItem { [weak self, weak webView] in
                    guard let self = self, let webView = webView else { return }
                    guard self.parent.isVisible, self.isHTMLLoaded else { return }
                    let latest = self.parent.markdownText
                    guard self.lastRenderedMarkdown != latest else { return }
                    self.lastRenderedMarkdown = latest
                    self.parent.applyMarkdownContent(latest, to: webView)
                }
                pendingWorkItem = workItem
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: workItem)
            }

            func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
                isHTMLLoaded = true
                guard parent.isVisible else { return }
                let latest = parent.markdownText
                if lastRenderedMarkdown != latest {
                    lastRenderedMarkdown = latest
                    parent.applyMarkdownContent(latest, to: webView)
                }
            }

            func webView(
                _ webView: WKWebView,
                decidePolicyFor navigationAction: WKNavigationAction,
                decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
            ) {
                guard let url = navigationAction.request.url else {
                    decisionHandler(.cancel)
                    return
                }

                if url.isFileURL || url.absoluteString == "about:blank" {
                    decisionHandler(.allow)
                    return
                }

                if navigationAction.navigationType == .linkActivated {
                    NSWorkspace.shared.open(url)
                }
                decisionHandler(.cancel)
            }
        }
    }
}
