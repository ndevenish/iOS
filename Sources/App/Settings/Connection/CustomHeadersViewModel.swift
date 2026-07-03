import Foundation
import Shared

/// View model backing `CustomHeadersView`. Manages the list of custom HTTP headers that are attached to
/// every request targeting the server's external URL, and persists them onto the server's `ConnectionInfo`.
@MainActor
final class CustomHeadersViewModel: ObservableObject {
    struct HeaderEntry: Identifiable, Equatable {
        let id = UUID()
        var name: String
        var value: String
    }

    let server: Server

    @Published var entries: [HeaderEntry]

    init(server: Server) {
        self.server = server
        self.entries = server.info.connection.externalHeaders
            .sorted { $0.key.lowercased() < $1.key.lowercased() }
            .map { HeaderEntry(name: $0.key, value: $0.value) }
    }

    /// The external URL these headers apply to, for display in the footer, or nil when none is configured.
    var externalURLString: String? {
        server.info.connection.address(for: .external)?.absoluteString
    }

    func addEntry() {
        entries.append(HeaderEntry(name: "", value: ""))
    }

    func removeEntries(at offsets: IndexSet) {
        entries.remove(atOffsets: offsets)
        save()
    }

    /// Persists the current entries onto the server. Entries with a blank (trimmed) name are dropped; on a
    /// duplicate name the last entry wins. Safe to call repeatedly (e.g. on disappear and after edits).
    func save() {
        var headers: [String: String] = [:]
        for entry in entries {
            let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            headers[name] = entry.value
        }

        guard headers != server.info.connection.externalHeaders else { return }

        server.update { info in
            info.connection.externalHeaders = headers
        }
    }
}
