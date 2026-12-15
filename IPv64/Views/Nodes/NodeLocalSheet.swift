import SwiftUI
import IPv64

/// Direct access to a node by address and node API key (Android `NodeLocalSheet`).
/// `nodeId == nil` connects a new node, otherwise it edits the stored access of that node.
struct NodeLocalSheet: View {
    @Environment(ConnectedNodes.self) private var nodes
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    var nodeId: String?
    /// Address found by the network scan; prefilled and shown with a friendlier intro.
    var initialAddress: String? = nil

    @State private var address = ""
    @State private var apiKey = ""
    @State private var inlineError: String?
    @State private var isConnecting = false
    @State private var storedKeyExists = false
    @State private var differentNode: DifferentNode?
    @ScaledMetric(relativeTo: .caption) private var stepSize = 22.0

    private struct DifferentNode {
        let id: String
        let remoteId: String
    }

    private var isNew: Bool { nodeId == nil }

    /// Normalised address when it differs from the input (shown under the field).
    private var preview: String? {
        guard let url = LocalNodeURL.normalizeLocalNodeUrl(address),
              url != address.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return url
    }

    private var heading: LocalizedStringKey { isNew ? "Connect your node" : "Direct access" }

    private var intro: LocalizedStringKey {
        if initialAddress != nil { return "Found in your network. Just add an API key." }
        return isNew ? "Connect to your node by IP or link. No account needed." : "Change the address or API key of this node."
    }

    /// Web interface of the node: the normalised address without the trailing `/api`.
    private var webURL: URL? {
        guard var url = LocalNodeURL.normalizeLocalNodeUrl(address) else { return nil }
        if url.hasSuffix("/api") { url.removeLast(4) }
        return URL(string: url)
    }

    var body: some View {
        DynDNSSheet(title: isNew ? "Connect directly" : "Direct access", confirmLabel: "Connect",
                    confirmEnabled: address.nonBlank != nil && (apiKey.nonBlank != nil || storedKeyExists),
                    isBusy: isConnecting, onConfirm: { Task { await connect() } }) {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.system(size: 40))
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(heading).font(.headline)
                        Text(intro).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "network").foregroundStyle(.orange).frame(width: 24).accessibilityHidden(true)
                    TextField("Address", text: $address, prompt: Text(verbatim: "http://192.168.1.10:8080/api"))
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            } header: {
                Text("Address")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("IP or link — port 8080 and /api are added automatically.")
                    if let preview {
                        Label("Connects to \(preview)", systemImage: "checkmark.circle.fill")
                            .symbolRenderingMode(.multicolor)
                    }
                }
            }
            .disabled(isConnecting)
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "key.fill").foregroundStyle(.orange).frame(width: 24).accessibilityHidden(true)
                    SecureField("API key", text: $apiKey, prompt: Text(verbatim: "node64_…"))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if apiKey.isEmpty {
                        PasteButton(payloadType: String.self) { strings in
                            if let first = strings.first?.trimmingCharacters(in: .whitespacesAndNewlines) { apiKey = first }
                        }
                        .labelStyle(.iconOnly)
                        .buttonBorderShape(.capsule)
                    }
                }
                DisclosureGroup("Where do I find the key?") {
                    VStack(alignment: .leading, spacing: 10) {
                        step(1, "Open the node's web interface in your browser")
                        step(2, "Open the API tab and create a key")
                        step(3, "Copy the key and paste it here")
                        if let webURL {
                            Button("Open web interface", systemImage: "safari") { openURL(webURL) }
                                .buttonStyle(.bordered)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("API key")
            } footer: {
                if storedKeyExists { Text("Leave empty to keep the saved key.") }
            }
            .disabled(isConnecting)
            warning
            if isConnecting {
                Section {
                    Label {
                        Text("Connecting...").foregroundStyle(.secondary)
                    } icon: {
                        ProgressView()
                    }
                }
            }
            if let inlineError {
                Section {
                    Label(inlineError, systemImage: "exclamationmark.circle.fill")
                        .font(.footnote).foregroundStyle(.red)
                }
            }
        }
        .onChange(of: address) { inlineError = nil }
        .onChange(of: apiKey) { inlineError = nil }
        .task { load() }
        .alert("Different node?", isPresented: Binding(get: { differentNode != nil }, set: { if !$0 { differentNode = nil } }),
               presenting: differentNode) { _ in
            Button("OK") { Task { await finish() } }
        } message: { node in
            Text("The node at this address reports the ID \(node.remoteId) instead of \(node.id). The connection was saved anyway — check the address if this is unexpected.")
        }
        .appReadableWidth()
        .presentationDetents([.large])
    }

    @ViewBuilder private var warning: some View {
        switch NodesLogic.insecureWarning(for: address) {
        case .none:
            EmptyView()
        case .local:
            Section {
                Label("The key is sent unencrypted on your local network.", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(.orange)
            }
        case .internet:
            Section {
                Label("The API key is sent unencrypted over the internet. Use https:// or a VPN if you can.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(.red)
            }
        }
    }

    private func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: "\(n)").font(.caption.bold()).foregroundStyle(.white)
                .frame(width: stepSize, height: stepSize).background(.orange, in: .circle)
                .accessibilityHidden(true)
            Text(text).font(.subheadline)
        }
    }

    private func load() {
        if let initialAddress, address.isEmpty { address = initialAddress }
        guard let nodeId, let access = nodes.access(for: nodeId) else { return }
        if address.isEmpty { address = access.url }
        storedKeyExists = true
    }

    private func connect() async {
        guard let url = LocalNodeURL.normalizeLocalNodeUrl(address) else {
            inlineError = LocalNodeURL.invalidInputMessage(address)
            return
        }
        let typed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = typed.isEmpty ? (nodeId.flatMap { nodes.access(for: $0)?.key } ?? "") : typed
        guard NodesLogic.isValidApiKey(key) else {
            inlineError = String(localized: "The API key contains invalid characters.")
            return
        }
        guard let client = NodeClientFactory.client(url: url, key: key) else {
            inlineError = LocalNodeURL.invalidInputMessage(address)
            return
        }
        address = url
        inlineError = nil
        isConnecting = true
        defer { isConnecting = false }
        do {
            _ = try await client.node.health()
            let status = try await client.node.status()
            let remoteId = status.node?.id?.nonBlank
            let id: String
            if let nodeId {
                id = nodeId
                try LocalNodeStore.save(id: nodeId, url: url, key: key, owner: nodes.owner)
            } else {
                guard let remoteId else {
                    inlineError = String(localized: "The node did not report its ID. Update Node64 and try again.")
                    return
                }
                id = remoteId
                try LocalNodeStore.save(id: remoteId, url: url, key: key, owner: nodes.owner, name: status.node?.name?.nonBlank)
            }
            if let modules = status.modules { LocalNodeStore.saveModules(id, modules: modules) }
            nodes.push(id)
            apiKey = ""
            if let remoteId, remoteId != id {
                differentNode = DifferentNode(id: id, remoteId: remoteId)
            } else {
                await finish()
            }
        } catch is CancellationError {
        } catch let error as SecureStore.StoreError {
            inlineError = error.localizedDescription
        } catch {
            inlineError = ErrorText.node(error).titledText
        }
    }

    /// Updates the tab flags, then closes the sheet.
    private func finish() async {
        isConnecting = true
        nodes.refresh()
        await nodes.refreshModules()
        isConnecting = false
        dismiss()
    }
}
