import SwiftUI

/// Message composer: growing text field, model selector, send/stop button,
/// attachment & voice placeholders, dev-mode character counter.
struct ComposerView: View {
    @Bindable var viewModel: ChatViewModel
    let providers: ProviderRegistry
    let settings: SettingsStore

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 6) {
            if settings.developerModeEnabled {
                HStack {
                    Spacer()
                    Text("\(viewModel.composerText.count) chars")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal)
            }

            HStack(alignment: .bottom, spacing: 8) {
                Menu {
                    attachmentMenu
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel("Attachments")

                TextField("Message", text: $viewModel.composerText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...6)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .focused($isFocused)
                    .onSubmit { viewModel.send() }

                sendOrStopButton
            }
            .padding(.horizontal)

            modelSelector
                .padding(.bottom, 6)
        }
        .padding(.top, 8)
        .background(.bar)
    }

    @ViewBuilder
    private var sendOrStopButton: some View {
        if viewModel.isStreaming {
            Button {
                viewModel.stopStreaming()
            } label: {
                Image(systemName: "stop.circle.fill")
                    .font(.title)
                    .foregroundStyle(.red)
            }
            .accessibilityLabel("Stop generating")
        } else {
            Button {
                viewModel.send()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title)
                    .foregroundStyle(viewModel.canSend ? Color.accentColor : Color.secondary)
            }
            .disabled(!viewModel.canSend)
            .accessibilityLabel("Send message")
            .keyboardShortcut(.return, modifiers: .command)
        }
    }

    @ViewBuilder
    private var attachmentMenu: some View {
        // Placeholders per the roadmap: voice and attachments ship later.
        Button {} label: {
            Label("Photo (Coming Soon)", systemImage: "photo")
        }
        .disabled(true)
        Button {} label: {
            Label("Voice (Coming Soon)", systemImage: "mic")
        }
        .disabled(true)
    }

    private var modelSelector: some View {
        Menu {
            ForEach(providers.all) { descriptor in
                Section(descriptor.displayName) {
                    ForEach(descriptor.defaultModels) { model in
                        Button {
                            settings.selectedProviderID = descriptor.id
                            settings.selectedModelID = model.id
                        } label: {
                            if settings.selectedModelID == model.id {
                                Label(model.displayName, systemImage: "checkmark")
                            } else {
                                Text(model.displayName)
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "cpu")
                Text(currentModelName)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .accessibilityLabel("Select AI model")
    }

    private var currentModelName: String {
        providers.descriptor(id: settings.selectedProviderID)?
            .defaultModels.first(where: { $0.id == settings.selectedModelID })?
            .displayName ?? settings.selectedModelID
    }
}
