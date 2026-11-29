import SwiftUI

@main
struct FCCiOSApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView().preferredColorScheme(.dark)
        }
    }
}

struct ContentView: View {
    private let runtimeStatus = "Python runtime is not bundled yet"

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Free Claude Code").font(.largeTitle.bold())
                    Text("iOS port").font(.subheadline).foregroundStyle(.secondary)
                }
                GroupBox("Runtime") {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Not initialized").font(.headline)
                            Text(runtimeStatus).font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                GroupBox("移植状況") {
                    VStack(alignment: .leading, spacing: 10) {
                        statusRow("ネイティブアプリ基盤", done: true)
                        statusRow("Python 3.14 iOS runtime", done: false)
                        statusRow("FCC依存ライブラリ", done: false)
                        statusRow("FCCサーバー統合", done: false)
                        statusRow("管理画面・設定", done: false)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                Spacer(minLength: 0)
                Text("この初期版はアプリ基盤です。FCCサーバーはまだ起動しません。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle("FCC")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func statusRow(_ title: String, done: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? Color.green : Color.secondary)
            Text(title)
            Spacer()
            Text(done ? "準備済み" : "未実装")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
