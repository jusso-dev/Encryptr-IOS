import SwiftUI

struct SettingsView: View {
    let dependencies: AppDependencies

    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: SettingsViewModel
    @State private var apiKeyDrafts: [String: String] = [:]
    @State private var showPublicKeys = false
    @State private var confirmDeleteAccount = false
    @State private var confirmDeleteLocalData = false

    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        _viewModel = State(initialValue: SettingsViewModel(dependencies: dependencies))
    }

    var body: some View {
        NavigationStack {
            settingsForm
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                await viewModel.load()
                refreshAPIKeyDrafts()
            }
            .sheet(isPresented: $showPublicKeys) {
                publicKeysSheet
            }
            .confirmationDialog(
                "Delete local data?",
                isPresented: $confirmDeleteLocalData,
                titleVisibility: .visible
            ) {
                Button("Delete Local Data", role: .destructive) {
                    Task { await viewModel.deleteLocalData() }
                }
            } message: {
                Text("This removes conversations, drafts, identity keys, and master keys from this device.")
            }
            .confirmationDialog(
                "Delete account?",
                isPresented: $confirmDeleteAccount,
                titleVisibility: .visible
            ) {
                Button("Delete Account", role: .destructive) {
                    Task { await viewModel.deleteAccount() }
                }
            } message: {
                Text("The current backend only supports local sign-out and local data deletion.")
            }
            .alert(
                "Something Went Wrong",
                isPresented: Binding(
                    get: { viewModel.errorMessage != nil },
                    set: { if !$0 { viewModel.errorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
        }
    }

    private var settingsForm: some View {
        Form {
            accountSection
            appearanceSection
            providerSection
            privacySection
            developerSection
            keysSection
            dataSection
            aboutSection
        }
    }

    @ViewBuilder
    private var accountSection: some View {
        Section("Account") {
            if let account = viewModel.account {
                LabeledContent("Status", value: account.kind == .registered ? "Registered" : "Local only")
                if let email = account.email {
                    LabeledContent("Email", value: email)
                }
                LabeledContent("Created", value: account.createdAt.formatted(date: .abbreviated, time: .shortened))

                Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right") {
                    Task { await viewModel.signOut() }
                }

                Button("Delete Account", systemImage: "person.crop.circle.badge.xmark", role: .destructive) {
                    confirmDeleteAccount = true
                }
            } else {
                ContentUnavailableView {
                    Label("No Account", systemImage: "person.crop.circle")
                } description: {
                    Text("Use a local-only session to generate device keys and keep chats on this device.")
                } actions: {
                    Button("Start Local Session", systemImage: "person.badge.key") {
                        Task { await viewModel.signInAnonymously() }
                    }
                }
            }
        }
    }

    private var appearanceSection: some View {
        Section("Appearance") {
            Picker("Theme", selection: themeSelection) {
                ForEach(AppTheme.allCases) { theme in
                    Text(theme.label).tag(theme)
                }
            }
        }
    }

    @ViewBuilder
    private var providerSection: some View {
        Section("Provider") {
            Picker("Provider", selection: providerSelection) {
                ForEach(viewModel.providers.all) { descriptor in
                    Text(descriptor.displayName).tag(descriptor.id)
                }
            }

            if viewModel.modelsForSelectedProvider.isEmpty {
                LabeledContent("Model", value: "No models available")
            } else {
                Picker("Model", selection: modelSelection) {
                    ForEach(viewModel.modelsForSelectedProvider) { model in
                        Text(model.displayName).tag(model.id)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var privacySection: some View {
        Section("Privacy") {
            Toggle("Biometric Lock", isOn: biometricLockBinding)
            Toggle("Hide Conversation Previews", isOn: hidePreviewsBinding)

            LabeledContent("Biometry", value: biometryLabel)

            if viewModel.jailbreak.isLikelyJailbroken {
                Label("Device integrity warning: this device appears to be modified.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder
    private var developerSection: some View {
        Section("Developer") {
            Toggle("Developer Mode", isOn: developerModeBinding)

            if viewModel.settings.developerModeEnabled {
                TextField("Server URL", text: serverURLBinding)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                Text("Server URL changes apply after the app restarts.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                ForEach(apiKeyProviders) { descriptor in
                    apiKeyEditor(for: descriptor)
                }
            }
        }
    }

    private var keysSection: some View {
        Section {
            Button("Show Public Keys", systemImage: "key.viewfinder") {
                showPublicKeys = true
            }
            .disabled(viewModel.exportablePublicKeys.isEmpty)
        } header: {
            Text("Keys")
        } footer: {
            Text("Only public identity keys are exportable. Private keys stay on this device.")
        }
    }

    private var dataSection: some View {
        Section {
            Button("Delete Local Data", systemImage: "trash", role: .destructive) {
                confirmDeleteLocalData = true
            }
        } header: {
            Text("Data")
        } footer: {
            Text("Deletes the local database and device key material. Encrypted data without keys is unrecoverable.")
        }
    }

    private var aboutSection: some View {
        Section("About") {
            LabeledContent("Version", value: viewModel.appVersion)
        }
    }

    private var biometryLabel: String {
        switch viewModel.biometrics.availableBiometry {
        case .faceID: "Face ID"
        case .touchID: "Touch ID"
        case .none: "Unavailable"
        }
    }

    private var apiKeyProviders: [ProviderDescriptor] {
        viewModel.providers.all.filter(\.requiresAPIKey)
    }

    private var publicKeysSheet: some View {
        NavigationStack {
            ScrollView {
                Text(viewModel.exportablePublicKeys)
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("Public Keys")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { showPublicKeys = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Copy", systemImage: "doc.on.doc") {
                        dependencies.clipboard.copy(viewModel.exportablePublicKeys)
                    }
                    .disabled(viewModel.exportablePublicKeys.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func apiKeyEditor(for descriptor: ProviderDescriptor) -> some View {
        VStack(alignment: .leading) {
            SecureField(
                "\(descriptor.displayName) API key",
                text: apiKeyBinding(for: descriptor.id)
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textContentType(.password)

            HStack {
                Button("Save \(descriptor.displayName) Key", systemImage: "key") {
                    saveAPIKey(for: descriptor.id)
                }
                Spacer()
                Button("Remove", systemImage: "trash", role: .destructive) {
                    removeAPIKey(for: descriptor.id)
                }
                .disabled(apiKeyDrafts[descriptor.id, default: ""].isEmpty)
            }
            .font(.callout)
        }
    }

    private var themeSelection: Binding<AppTheme> {
        Binding(
            get: { viewModel.settings.theme },
            set: { viewModel.settings.theme = $0 }
        )
    }

    private var providerSelection: Binding<String> {
        Binding(
            get: { viewModel.settings.selectedProviderID },
            set: { viewModel.selectProvider($0) }
        )
    }

    private var modelSelection: Binding<String> {
        Binding(
            get: { viewModel.settings.selectedModelID },
            set: { viewModel.settings.selectedModelID = $0 }
        )
    }

    private var biometricLockBinding: Binding<Bool> {
        Binding(
            get: { viewModel.settings.biometricLockEnabled },
            set: { viewModel.settings.biometricLockEnabled = $0 }
        )
    }

    private var hidePreviewsBinding: Binding<Bool> {
        Binding(
            get: { viewModel.settings.hideConversationPreviews },
            set: { viewModel.settings.hideConversationPreviews = $0 }
        )
    }

    private var developerModeBinding: Binding<Bool> {
        Binding(
            get: { viewModel.settings.developerModeEnabled },
            set: { viewModel.settings.developerModeEnabled = $0 }
        )
    }

    private var serverURLBinding: Binding<String> {
        Binding(
            get: { viewModel.settings.serverURLString },
            set: { viewModel.settings.serverURLString = $0 }
        )
    }

    private func apiKeyBinding(for providerID: String) -> Binding<String> {
        Binding(
            get: { apiKeyDrafts[providerID, default: ""] },
            set: { apiKeyDrafts[providerID] = $0 }
        )
    }

    private func refreshAPIKeyDrafts() {
        for descriptor in viewModel.providers.all where descriptor.requiresAPIKey {
            apiKeyDrafts[descriptor.id] = viewModel.settings.apiKey(for: descriptor.id) ?? ""
        }
    }

    private func saveAPIKey(for providerID: String) {
        let trimmed = apiKeyDrafts[providerID, default: ""]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        viewModel.settings.setAPIKey(trimmed, for: providerID)
        apiKeyDrafts[providerID] = trimmed
    }

    private func removeAPIKey(for providerID: String) {
        viewModel.settings.setAPIKey("", for: providerID)
        apiKeyDrafts[providerID] = ""
    }
}

#Preview {
    SettingsView(dependencies: .preview())
}
