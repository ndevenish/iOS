import Shared
import SwiftUI

/// Lets the user configure custom HTTP headers that are attached to every request targeting the server's
/// external URL (REST, WebSocket, and the top-level webview navigation). Intended for authenticating
/// reverse proxies sitting in front of the external address.
struct CustomHeadersView: View {
    @StateObject private var viewModel: CustomHeadersViewModel

    init(server: Server) {
        _viewModel = StateObject(wrappedValue: CustomHeadersViewModel(server: server))
    }

    var body: some View {
        List {
            Section {
                ForEach($viewModel.entries) { $entry in
                    VStack(alignment: .leading, spacing: DesignSystem.Spaces.half) {
                        TextField(
                            L10n.Settings.ConnectionSection.CustomHeaders.namePlaceholder,
                            text: $entry.name
                        )
                        .font(.body.monospaced())
                        .autocapitalization(.none)
                        .autocorrectionDisabled()

                        TextField(
                            L10n.Settings.ConnectionSection.CustomHeaders.valuePlaceholder,
                            text: $entry.value
                        )
                        .font(.callout.monospaced())
                        .foregroundColor(.secondary)
                        .autocapitalization(.none)
                        .autocorrectionDisabled()
                    }
                    .padding(.vertical, DesignSystem.Spaces.half)
                }
                .onDelete { offsets in
                    viewModel.removeEntries(at: offsets)
                }

                Button(action: viewModel.addEntry) {
                    Label(
                        L10n.Settings.ConnectionSection.CustomHeaders.addHeader,
                        systemSymbol: .plusCircle
                    )
                }
            } header: {
                Text(L10n.Settings.ConnectionSection.CustomHeaders.header)
            } footer: {
                Text(footerText)
            }
        }
        .navigationTitle(L10n.Settings.ConnectionSection.CustomHeaders.title)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            viewModel.save()
        }
    }

    private var footerText: String {
        if let externalURLString = viewModel.externalURLString {
            return L10n.Settings.ConnectionSection.CustomHeaders.footer(externalURLString)
        } else {
            return L10n.Settings.ConnectionSection.CustomHeaders.FooterNoUrl.message
        }
    }
}
