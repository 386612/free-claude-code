import SwiftUI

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
    @State private var isStarting = false

    var body: some View {
        NavigationStack {
            List {
                Section("実行環境") {
                    LabeledContent("組み込み CPython", value: pythonStatus)
                    Button {
                        startPython()
                    } label: {
                        if isStarting {
                            ProgressView()
                        } else {
                            Text("Python を初期化")
                        }
                    }
                    .disabled(isStarting || pythonStatus == "準備完了")
                }

                Section("移植の進捗") {
                    Label("iOS アプリ基盤", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Label("CPython 3.14.10 の組み込み", systemImage: "hammer")
                    Label("FCC サーバーの起動", systemImage: "clock")
                    Label("管理画面の統合", systemImage: "clock")
                    Label("iOS 対応プロバイダー", systemImage: "clock")
                }

                Section("現在のビルドについて") {
                    Text("このビルドで確認できるのは、組み込み Python 実行環境の初期化までです。FCC の API サーバー、管理画面、プロバイダー機能はまだ起動しません。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Free Claude Code")
            .environment(\.locale, Locale(identifier: "ja"))
        }
    }

    private func startPython() {
        isStarting = true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try FCCPythonRuntime().start()
                DispatchQueue.main.async {
                    pythonStatus = "準備完了"
                    isStarting = false
                }
            } catch {
                DispatchQueue.main.async {
                    pythonStatus = "失敗: \(error.localizedDescription)"
                    isStarting = false
                }
            }
        }
    }
}
