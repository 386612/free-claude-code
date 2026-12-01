import SwiftUI
import WebKit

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

                        Section("移植状況") {
                            Label("iOSアプリ基盤", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Label("CPython 3.14.10", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Label("純Python依存パッケージ", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Label("FCC APIサーバー", systemImage: "hourglass")
                            Label("管理画面の日本語化", systemImage: "clock")
                            Label("iOS非対応機能の移植", systemImage: "clock")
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
                    ToolbarItem(placement: .topBarTrailing) {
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

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if webView.url != url {
            webView.load(URLRequest(url: url))
        }
    }
}
