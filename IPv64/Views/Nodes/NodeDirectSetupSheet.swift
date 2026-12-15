import SwiftUI
import IPv64

/// Onboarding for direct node access: explains the benefits, finds nodes in the local network and connects them.
struct NodeDirectSetupSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(ConnectedNodes.self) private var nodes

    private enum Target: Identifiable {
        case found(FoundNode), manual
        var id: String {
            switch self {
            case .found(let node): "found-\(node.id)"
            case .manual: "manual"
            }
        }
    }

    private enum Scan {
        case idle, scanning
        case done([FoundNode])
    }

    @State private var target: Target?
    @State private var scan = Scan.idle
    @State private var scanTask: Task<Void, Never>?
    @ScaledMetric private var benefitIconSize = 40.0

    private var connectedURLs: Set<String> { Set(nodes.ids.compactMap { LocalNodeStore.url($0) }) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    hero
                    benefits
                    findSection
                    Button("Enter address manually") { target = .manual }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Connect directly")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
        .sheet(item: $target, onDismiss: { nodes.refresh() }) { target in
            switch target {
            case .found(let found): NodeLocalSheet(initialAddress: found.apiURL)
            case .manual: NodeLocalSheet()
            }
        }
        .onDisappear { scanTask?.cancel() }
        .appReadableWidth()
        .presentationDetents([.large])
    }

    private var hero: some View {
        VStack(spacing: 8) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 56))
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text("Get more out of your nodes").font(.title2.bold()).multilineTextAlignment(.center)
            Text("Connect your Node64 directly with this device.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }

    private var benefits: some View {
        VStack(spacing: 10) {
            benefit("waveform.path.ecg", .green, "Live status", "Updates every 5 seconds")
            benefit("doc.text", .blue, "Logs", "See what your node is doing")
            benefit("switch.2", .orange, "Modules", "Turn modules on and off")
            benefit("network", .purple, "Proxy64 & DNS64", "Manage them right in the app")
        }
    }

    private func benefit(_ icon: String, _ color: Color, _ title: LocalizedStringKey, _ line: LocalizedStringKey) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .foregroundStyle(.white)
                .frame(width: benefitIconSize, height: benefitIconSize)
                .background(color.gradient, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).bold()
                Text(line).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    // MARK: Search

    private var findSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Find nodes in your network").font(.headline)
            switch scan {
            case .idle:
                searchButton("Search network")
                Text("Your iPhone must be in the same Wi-Fi as the node.").font(.footnote).foregroundStyle(.secondary)
            case .scanning:
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Searching your network…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 50)
            case .done(let found):
                let fresh = found.filter { !connectedURLs.contains($0.apiURL) }
                if fresh.isEmpty {
                    // Found nodes drop out of the list once connected; don't call that "no node found".
                    (found.isEmpty ? Text("No node found. Make sure it is running and in the same network.")
                        : Text("All nodes are connected directly.")).foregroundStyle(.secondary)
                    searchButton("Search again")
                } else {
                    ForEach(fresh) { foundCard($0) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("1. Open web interface")
                        Text("2. Create a key on the API tab and copy it")
                        Text("3. Tap Connect and paste it")
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func searchButton(_ title: LocalizedStringKey) -> some View {
        Button { startScan() } label: {
            Label(title, systemImage: "wifi").frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    private func foundCard(_ found: FoundNode) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Node64").bold()
                Text(verbatim: [found.version.map { "v\($0)" }, found.webURL.host()].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            HStack {
                Button("Open web interface") { openURL(found.webURL) }.buttonStyle(.bordered)
                Button("Connect") { target = .found(found) }.buttonStyle(.borderedProminent)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
    }

    private func startScan() {
        scanTask?.cancel()
        scan = .scanning
        scanTask = Task {
            let found = await NodeScanner.scan()
            if !Task.isCancelled { scan = .done(found) }
        }
    }
}
