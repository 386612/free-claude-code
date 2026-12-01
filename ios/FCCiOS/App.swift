import SwiftUI
import WebKit
import UIKit
import UniformTypeIdentifiers

@main
struct FCCiOSApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    @State private var pythonStatus = "未初期化"
    @State private var serverStatus = "停止中"
    @State private var isStarting = false
    @State private var adminURL: URL?
    @State private var errorMessage: String?
    private let runtime = FCCPythonRuntime()

    var body: some View {
        NavigationStack {
            Group {
                if let adminURL {
                    AdminWebView(url: adminURL)
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    List {
                        Section("実行環境") {
                            LabeledContent("組み込み Python", value: pythonStatus)
                            LabeledContent("FCC サーバー", value: serverStatus)
                            Button {
                                startFCC()
                            } label: {
                                HStack {
                                    if isStarting {
                                        ProgressView()
                                    }
                                    Text(isStarting ? "起動しています…" : (serverStatus == "稼働中" ? "管理画面を開く" : "FCCを起動"))
                                }
                            }
                            .disabled(isStarting || serverStatus == "起動中")
                        }

                        if let errorMessage {
                            Section("起動エラー") {
                                Text(errorMessage)
                                    .font(.footnote)
                                    .foregroundStyle(.red)
                                    .textSelection(.enabled)
                            }
                        }

                        Section("ツール") {
                            NavigationLink {
                                PythonTerminalView(runtime: runtime)
                            } label: {
                                Label("Pythonターミナル", systemImage: "terminal")
                            }
                        }

                        Section("移植状況") {
                            Label("iOSアプリ基盤", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Label("CPython 3.14.10", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Label("純Python依存パッケージ", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Label("FCC APIサーバー（実機確認待ち）", systemImage: "hourglass")
                            Label("管理画面の日本語化（基本対応）", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Label("CLI連携・フォルダー選択のiOS対応", systemImage: "clock")
                        }

                        Section {
                            Text("サーバーはこのアプリ内で起動し、管理画面はローカル接続で表示します。初回起動には時間がかかる場合があります。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Free Claude Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if adminURL != nil {
                    ToolbarItemGroup(placement: .navigationBarTrailing) {
                        NavigationLink {
                            PythonTerminalView(runtime: runtime)
                        } label: {
                            Image(systemName: "terminal")
                        }
                        .accessibilityLabel("Pythonターミナル")
                        Button("ホーム") { adminURL = nil }
                    }
                }
            }
            .environment(\.locale, Locale(identifier: "ja"))
        }
    }

    private func startFCC() {
        isStarting = true
        errorMessage = nil
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try runtime.start()
                DispatchQueue.main.async {
                    pythonStatus = "準備完了"
                    serverStatus = "起動中"
                }
                var serverError: NSError?
                let port = runtime.startServer(error: &serverError)
                if let serverError { throw serverError }
                guard port > 0, let url = URL(string: "http://127.0.0.1:\(port)/admin") else {
                    throw NSError(
                        domain: "FCCiOS",
                        code: 1,
                        userInfo: [NSLocalizedDescriptionKey: "管理画面のURLを作成できません。"]
                    )
                }
                DispatchQueue.main.async {
                    serverStatus = "稼働中"
                    adminURL = url
                    isStarting = false
                }
            } catch {
                DispatchQueue.main.async {
                    serverStatus = "起動失敗"
                    errorMessage = error.localizedDescription
                    isStarting = false
                }
            }
        }
    }
}

struct AdminWebView: UIViewRepresentable {
    let url: URL

    func makeCoordinator() -> FolderPickerCoordinator {
        FolderPickerCoordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        let contentController = WKUserContentController()
        contentController.add(context.coordinator, name: "fccFolderPicker")
        contentController.addUserScript(
            WKUserScript(
                source: Self.folderPickerBridgeScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
        )
        contentController.addUserScript(
            WKUserScript(
                source: Self.japaneseLocalizationScript,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: false
            )
        )
        configuration.userContentController = contentController
        let webView = WKWebView(frame: .zero, configuration: configuration)
        context.coordinator.webView = webView
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.webView = webView
        if webView.url != url {
            webView.load(URLRequest(url: url))
        }
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: FolderPickerCoordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "fccFolderPicker")
        webView.uiDelegate = nil
        coordinator.webView = nil
    }

    private static let folderPickerBridgeScript = #"""
    (() => {
      const pending = new Map();
      window.__fccResolveFolderPicker = (id, result) => {
        const callbacks = pending.get(id);
        if (!callbacks) return;
        pending.delete(id);
        if (result?.error) callbacks.reject(new Error(result.error));
        else callbacks.resolve(result);
      };
      window.__fccNativePickFolder = (initialPath) => new Promise((resolve, reject) => {
        const id = `${Date.now()}-${Math.random().toString(36).slice(2)}`;
        pending.set(id, { resolve, reject });
        try {
          window.webkit.messageHandlers.fccFolderPicker.postMessage({
            id,
            initial_path: initialPath || null
          });
        } catch (error) {
          pending.delete(id);
          reject(error);
        }
      });
    })();
    """#

    private static let japaneseLocalizationScript = #"""
    (() => {
      const translations = [
        ["Checking account status", "アカウント状態を確認中"],
        ["Usage limits", "使用上限"],
        ["Provider status", "プロバイダー状態"],
        ["Not available", "利用不可"],
        ["Available", "利用可能"],
        ["Network", "ネットワーク"],
        ["Proxy", "プロキシ"],
        ["Timeout", "タイムアウト"],
        ["Rate limit", "レート制限"],
        ["Local model", "ローカルモデル"],
        ["Remote model", "リモートモデル"],
        ["Connected Accounts", "接続済みアカウント"],
        ["Keyboard shortcuts", "キーボードショートカット"],
        ["Custom providers", "カスタムプロバイダー"],
        ["Cloud Providers", "クラウドプロバイダー"],
        ["Local Providers", "ローカルプロバイダー"],
        ["OAuth Providers", "OAuthプロバイダー"],
        ["Provider Settings", "プロバイダー設定"],
        ["Code Sessions", "コードセッション"],
        ["Model Config", "モデル設定"],
        ["Save changes", "変更を保存"],
        ["Not configured", "未設定"],
        ["Not connected", "未接続"],
        ["Documentation", "ドキュメント"],
        ["Appearance", "外観"],
        ["Authentication", "認証"],
        ["Configuration", "設定"],
        ["Integrations", "連携"],
        ["Messaging", "メッセージング"],
        ["Dashboard", "ダッシュボード"],
        ["Disconnect", "切断"],
        ["Connected", "接続済み"],
        ["Configured", "設定済み"],
        ["Providers", "プロバイダー"],
        ["Provider", "プロバイダー"],
        ["Settings", "設定"],
        ["General", "一般"],
        ["Advanced", "詳細設定"],
        ["Account", "アカウント"],
        ["Language", "言語"],
        ["Keyboard", "キーボード"],
        ["Enabled", "有効"],
        ["Disabled", "無効"],
        ["Loading", "読み込み中"],
        ["Configure", "設定"],
        ["Connect", "接続"],
        ["Cancel", "キャンセル"],
        ["Apply", "適用"],
        ["Save", "保存"],
        ["Retry", "再試行"],
        ["Close", "閉じる"],
        ["Delete", "削除"],
        ["Remove", "削除"],
        ["Refresh", "更新"],
        ["Search", "検索"],
        ["Status", "状態"],
        ["Model", "モデル"],
        ["API Keys", "APIキー"],
        ["API Key", "APIキー"],
        ["Base URL", "ベースURL"],
        ["Description", "説明"],
        ["Default", "既定"],
        ["Usage", "使用状況"],
        ["Requests", "リクエスト"],
        ["Tokens", "トークン"],
        ["Logs", "ログ"],
        ["Error", "エラー"],
        ["Success", "成功"],
        ["Warning", "警告"],
        ["Back", "戻る"],
        ["Next", "次へ"],
        ["Previous", "前へ"],
        ["Home", "ホーム"],
        ["Create", "作成"],
        ["Update", "更新"],
        ["Test", "テスト"],
        ["Reset", "リセット"],
        ["Select", "選択"],
        ["Choose", "選択"],
        ["Browse", "参照"],
        ["Folder", "フォルダー"],
        ["Path", "パス"],
        ["Server", "サーバー"],
        ["Port", "ポート"],
        ["Host", "ホスト"],
        ["Version", "バージョン"],
        ["Theme", "テーマ"],
        ["Light", "ライト"],
        ["Dark", "ダーク"],
        ["System", "システム"],
        ["Send", "送信"],
        ["Message", "メッセージ"],
        ["New chat", "新しいチャット"],
        ["Clear", "クリア"],
        ["Copy", "コピー"],
        ["Copied", "コピーしました"],
        ["Run", "実行"],
        ["Stop", "停止"],
        ["Start", "開始"],
        ["Restart", "再起動"],
        ["Edit", "編集"],
        ["Add", "追加"],
        ["Name", "名前"],
        ["Time", "時間"],
        ["Cost", "コスト"],
        ["URL", "URL"],
        ["Admin", "管理"],
        ["Help", "ヘルプ"]
      ];

      const translate = (value) => {
        let result = value;
        for (const [english, japanese] of translations) {
          const pattern = new RegExp(english, "gi");
          result = result.replace(pattern, japanese);
        }
        return result;
      };

      const translateElement = (element) => {
        if (!(element instanceof Element)) return;
        if (element.closest("script,style,code,pre,textarea,input,[contenteditable='true']")) return;
        for (const attribute of ["placeholder", "title", "aria-label"]) {
          const value = element.getAttribute(attribute);
          if (value) {
            const localized = translate(value);
            if (localized !== value) element.setAttribute(attribute, localized);
          }
        }
        const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
        let node;
        while ((node = walker.nextNode())) {
          if (node.parentElement?.closest("script,style,code,pre,textarea,input,[contenteditable='true']")) continue;
          const value = node.nodeValue || "";
          const localized = translate(value);
          if (localized !== value) node.nodeValue = localized;
        }
      };

      const apply = () => translateElement(document.body);
      apply();
      const observer = new MutationObserver((records) => {
        for (const record of records) {
          if (record.type === "characterData") {
            const value = record.target.nodeValue || "";
            const localized = translate(value);
            if (localized !== value) record.target.nodeValue = localized;
          }
          for (const node of record.addedNodes || []) {
            if (node.nodeType === Node.ELEMENT_NODE) translateElement(node);
            else if (node.nodeType === Node.TEXT_NODE) {
              const value = node.nodeValue || "";
              const localized = translate(value);
              if (localized !== value) node.nodeValue = localized;
            }
          }
          if (record.type === "attributes") translateElement(record.target);
        }
      });
      if (document.documentElement) {
        observer.observe(document.documentElement, {
          subtree: true,
          childList: true,
          characterData: true,
          attributes: true,
          attributeFilter: ["placeholder", "title", "aria-label"]
        });
      }
    })();
    """#
}


final class FolderPickerCoordinator: NSObject, WKScriptMessageHandler, UIDocumentPickerDelegate, WKUIDelegate {
    weak var webView: WKWebView?
    private var pendingRequestID: String?
    private var openPanelCompletion: (([URL]?) -> Void)?
    private var scopedFolders: [String: URL] = [:]
    private var scopedFiles: [URL] = []

    deinit {
        for url in scopedFolders.values {
            url.stopAccessingSecurityScopedResource()
        }
        for url in scopedFiles {
            url.stopAccessingSecurityScopedResource()
        }
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard message.name == "fccFolderPicker",
              let body = message.body as? [String: Any],
              let requestID = body["id"] as? String else { return }
        guard pendingRequestID == nil else {
            resolve(requestID, result: ["error": "A folder picker is already open."])
            return
        }
        guard let webView, let presenter = topViewController(from: webView) else {
            resolve(requestID, result: ["error": "The iOS folder picker is unavailable."])
            return
        }

        pendingRequestID = requestID
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [.folder],
            asCopy: false
        )
        picker.delegate = self
        picker.allowsMultipleSelection = false
        presenter.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if let completion = openPanelCompletion {
            openPanelCompletion = nil
            for url in urls where url.startAccessingSecurityScopedResource() {
                scopedFiles.append(url)
            }
            completion(urls)
            return
        }
        guard let url = urls.first else {
            finish(path: nil)
            return
        }
        let path = url.standardizedFileURL.path
        if scopedFolders[path] == nil {
            guard url.startAccessingSecurityScopedResource() else {
                finish(error: "選択したフォルダーへのアクセスを開始できませんでした。")
                return
            }
            scopedFolders[path] = url
        }
        finish(path: path)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        if let completion = openPanelCompletion {
            openPanelCompletion = nil
            completion(nil)
        } else {
            finish(path: nil)
        }
    }

    private func finish(path: String? = nil, error: String? = nil) {
        guard let requestID = pendingRequestID else { return }
        pendingRequestID = nil
        var result: [String: Any] = ["path": path as Any? ?? NSNull()]
        if let error {
            result = ["error": error]
        }
        resolve(requestID, result: result)
    }

    private func resolve(_ requestID: String, result: [String: Any]) {
        guard
            let idData = try? JSONSerialization.data(withJSONObject: [requestID]),
            let idJSON = String(data: idData, encoding: .utf8),
            let resultData = try? JSONSerialization.data(withJSONObject: result),
            let resultJSON = String(data: resultData, encoding: .utf8)
        else { return }
        let idLiteral = String(idJSON.dropFirst().dropLast())
        webView?.evaluateJavaScript("window.__fccResolveFolderPicker?.(\(idLiteral), \(resultJSON));")
    }

    private func topViewController(from view: UIView) -> UIViewController? {
        guard var controller = view.window?.rootViewController else { return nil }
        while let presented = controller.presentedViewController {
            controller = presented
        }
        if let navigation = controller as? UINavigationController {
            return navigation.visibleViewController ?? navigation
        }
        if let tab = controller as? UITabBarController {
            return tab.selectedViewController ?? tab
        }
        return controller
    }

    @available(iOS 18.4, *)
    func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping ([URL]?) -> Void
    ) {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [.item],
            asCopy: false
        )
        openPanelCompletion = completionHandler
        picker.delegate = self
        picker.allowsMultipleSelection = parameters.allowsMultipleSelection
        topViewController(from: webView)?.present(picker, animated: true)
    }
}

struct PythonTerminalView: View {
    let runtime: FCCPythonRuntime

    @State private var source = "print('Hello, FCC')\n\n# 変数は次の実行でも保持されます\nvalue = 6 * 7\nvalue"
    @State private var output = ""
    @State private var isRunning = false
    @State private var outputTimer: Timer?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("出力", systemImage: "text.alignleft")
                    .font(.headline)
                Spacer()
                Button("コピー") {
                    UIPasteboard.general.string = output
                }
                .disabled(output.isEmpty)
                Button("消去") {
                    output = ""
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 10)

            ScrollView {
                Text(output.isEmpty ? "実行結果がここに表示されます。" : output)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(output.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding()
            }
            .background(Color(uiColor: .secondarySystemBackground))

            Divider()

            HStack {
                Text("Pythonコード")
                    .font(.headline)
                Spacer()
                if isRunning {
                    ProgressView("実行中")
                        .font(.caption)
                }
            }
            .padding(.horizontal)
            .padding(.top, 10)

            TextEditor(text: $source)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 150)
                .padding(.horizontal, 8)

            HStack {
                Text("CPython 3.14 • 同一セッションで変数を保持")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    runCode()
                } label: {
                    Label("実行", systemImage: "play.fill")
                        .frame(minWidth: 88)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isRunning || source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding()
        }
        .navigationTitle("Pythonターミナル")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            outputTimer?.invalidate()
            outputTimer = nil
        }
    }

    private func runCode() {
        guard !isRunning else { return }
        isRunning = true
        output = ""
        outputTimer?.invalidate()
        outputTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            output = runtime.readConsoleOutput()
        }

        let code = source
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try runtime.start()
                var executionError: NSError?
                _ = runtime.executePython(code, error: &executionError)
                if let executionError { throw executionError }
                DispatchQueue.main.async {
                    output = runtime.readConsoleOutput()
                    outputTimer?.invalidate()
                    outputTimer = nil
                    isRunning = false
                }
            } catch {
                DispatchQueue.main.async {
                    output = runtime.readConsoleOutput()
                    if !output.isEmpty { output += "\n" }
                    output += "実行エラー: \(error.localizedDescription)"
                    outputTimer?.invalidate()
                    outputTimer = nil
                    isRunning = false
                }
            }
        }
    }
}
