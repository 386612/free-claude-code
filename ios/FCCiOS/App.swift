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
    @State private var pythonStatus = "Not initialized"
    @State private var isStarting = false

    var body: some View {
        NavigationStack {
            List {
                Section("Runtime") {
                    LabeledContent("Embedded CPython", value: pythonStatus)
                    Button {
                        startPython()
                    } label: {
                        if isStarting {
                            ProgressView()
                        } else {
                            Text("Initialize Python runtime")
                        }
                    }
                    .disabled(isStarting || pythonStatus == "Ready")
                }

                Section("Implementation status") {
                    Label("Native iOS app shell", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Label("CPython 3.14.10 embedding", systemImage: "hammer")
                    Label("FCC server composition", systemImage: "clock")
                    Label("Admin UI integration", systemImage: "clock")
                    Label("iOS-compatible provider adapters", systemImage: "clock")
                }

                Section {
                    Text("This build initializes the embedded Python runtime only. The FCC API server and provider integrations are not yet started.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Free Claude Code")
        }
    }

    private func startPython() {
        isStarting = true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try FCCPythonRuntime().start()
                DispatchQueue.main.async {
                    pythonStatus = "Ready"
                    isStarting = false
                }
            } catch {
                DispatchQueue.main.async {
                    pythonStatus = "Failed: \\(error.localizedDescription)"
                    isStarting = false
                }
            }
        }
    }
}
