import SwiftUI

/// App shell: biometric lock gate wrapping the navigation stack.
struct RootView: View {
    let dependencies: AppDependencies

    @State private var isUnlocked = false
    @State private var isAuthenticating = false
    @Environment(\.scenePhase) private var scenePhase

    private var lockEnabled: Bool {
        dependencies.settings.biometricLockEnabled
    }

    var body: some View {
        ZStack {
            ConversationListView(dependencies: dependencies)
                .opacity(showLockScreen ? 0 : 1)
                .accessibilityHidden(showLockScreen)

            if showLockScreen {
                LockScreenView(isAuthenticating: isAuthenticating) {
                    Task { await unlock() }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: showLockScreen)
        .preferredColorScheme(colorScheme)
        .task {
            if lockEnabled { await unlock() } else { isUnlocked = true }
        }
        .onChange(of: scenePhase) { _, phase in
            // Re-lock when the app leaves the foreground.
            if phase == .background && lockEnabled {
                isUnlocked = false
            }
        }
    }

    private var showLockScreen: Bool {
        lockEnabled && !isUnlocked
    }

    private var colorScheme: ColorScheme? {
        switch dependencies.settings.theme {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    private func unlock() async {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        let reason = String(localized: "Unlock your encrypted conversations")
        isUnlocked = await dependencies.biometrics.authenticate(reason: reason)
    }
}

struct LockScreenView: View {
    var isAuthenticating: Bool
    var onUnlock: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Encryptr Locked")
                .font(.title2.bold())
            Text("Your conversations are encrypted on this device.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Button(action: onUnlock) {
                Label("Unlock", systemImage: "faceid")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isAuthenticating)
            .padding(.horizontal, 32)
            .padding(.bottom, 48)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }
}
