import SwiftUI

@main
struct EncryptrApp: App {
    @State private var dependencies: AppDependencies?
    @State private var startupError: String?

    var body: some Scene {
        WindowGroup {
            Group {
                if let dependencies {
                    RootView(dependencies: dependencies)
                } else if let startupError {
                    StartupFailureView(message: startupError)
                } else {
                    // Dependency graph construction is fast (<50ms); this
                    // state is visible for a single frame at most.
                    Color.clear
                        .task { start() }
                }
            }
        }
    }

    private func start() {
        do {
            let dependencies = try AppDependencies()
            // First launch mints the device identity; subsequent launches no-op.
            try dependencies.identity.ensureIdentity()
            self.dependencies = dependencies
        } catch {
            // Most likely a corrupted store; the user can delete local data.
            startupError = error.localizedDescription
        }
    }
}

/// Shown only when the encrypted database cannot be opened.
private struct StartupFailureView: View {
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label("Cannot Open Encryptr", systemImage: "exclamationmark.lock.fill")
        } description: {
            Text("The local encrypted database could not be opened.\n\(message)")
        }
    }
}
