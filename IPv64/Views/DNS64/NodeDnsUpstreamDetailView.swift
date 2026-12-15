import SwiftUI
import IPv64

/// Key figures and recent errors of one upstream server. The log API cannot filter by upstream, so the error rows are filtered here.
struct NodeDnsUpstreamDetailView: View {
    let server: Node64.DNS64UpstreamStats
    let dns: Node64.DNS64

    @State private var rows: [Node64.DNS64LogRow] = []
    @State private var scanned = 0
    @State private var total = 0
    @State private var loaded = false
    @State private var loadingMore = false
    @State private var failure: String?
    @State private var errorsExpanded = false

    private static let page = 500

    var body: some View {
        if #available(iOS 26.0, *) {
            content.setColorGradient(.orange)
        } else { content }
    }

    private var content: some View {
        List {
            figuresSection
            if let failure, scanned == 0 {
                Section { Text(verbatim: failure).foregroundStyle(.red) }
            } else if !loaded {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
            } else {
                HcCollapsibleSection(title: "Recent errors", isExpanded: $errorsExpanded) {
                    if rows.isEmpty && scanned >= total { Text("No errors in the query log.").foregroundStyle(.secondary) }
                    ForEach(rows.indices, id: \.self) { errorRow(rows[$0]) }
                    if let failure { Text(verbatim: failure).foregroundStyle(.red) }   // a failed "Load more" keeps the rows
                    if scanned < total {
                        Button("Load more") { Task { await load(more: true) } }.disabled(loadingMore)
                    }
                }
                Section {} footer: { Text("The history only reaches as far back as the query log is kept.") }
            }
        }
        .navigationTitle(server.name ?? server.url ?? "–")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load(more: false) }
    }

    private var figuresSection: some View {
        Section("Server") {
            LabeledContent("Queries", value: (server.requests ?? 0).formatted())
            LabeledContent("Errors", value: (server.errors ?? 0).formatted())
            LabeledContent("Ø response time", value: "\(dns64Ms(server.avgMs)) ms")
            LabeledContent("Answered first", value: (server.wins ?? 0).formatted())
            LabeledContent("Status", value: server.healthy == true ? String(localized: "Healthy") : String(localized: "Unhealthy"))
            if let until = server.pausedUntil, until > .now {
                LabeledContent("Paused until", value: until.formatted(date: .omitted, time: .shortened))
            }
            if let error = server.lastError?.nonBlank {
                VStack(alignment: .leading, spacing: 2) {
                    if let at = server.lastErrorAt {
                        Text("Last error \(at.formatted(date: .abbreviated, time: .standard))").font(.footnote).foregroundStyle(.secondary)
                    }
                    Text(verbatim: error)
                }
            }
        }
    }

    private func errorRow(_ row: Node64.DNS64LogRow) -> some View {
        let time = row.date?.formatted(date: .abbreviated, time: .standard) ?? "–"
        let detail = [row.qtype, row.rcode, row.reason, time].compactMap { $0?.nonBlank }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: row.domain ?? "–").font(.headline).lineLimit(2)
            Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
        }
    }

    private func load(more: Bool) async {
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page = try await dns.log(status: .error, limit: Self.page, offset: more ? scanned : 0)
            let fetched = page.rows ?? []
            // shortcut: the log's `upstream` format isn't documented, so match name, URL or host; switch to an `upstream=` API filter once Node64 has one.
            let keys = Set([server.name, server.url, server.url.flatMap { URL(string: $0)?.host() }].compactMap { $0?.nonBlank?.lowercased() })
            let mine = fetched.filter { row in row.upstream?.nonBlank.map { keys.contains($0.lowercased()) } ?? false }
            rows = more ? rows + mine : mine
            scanned = (more ? scanned : 0) + fetched.count
            total = page.total ?? scanned
            if fetched.isEmpty { total = scanned }
            failure = nil
        } catch {
            failure = ErrorText.node(error).titledText
        }
        loaded = true
    }
}
