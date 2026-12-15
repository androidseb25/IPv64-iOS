import SwiftUI
import IPv64

struct AlarmHistoryRoute: Hashable {}

/// Recently sent alarms (non-silent events) of all healthchecks, grouped by day, newest first.
struct AlarmHistoryView: View {
    @Environment(Session.self) private var session
    @State private var events: [HC2Event]?
    @State private var names: [String: String] = [:]
    @State private var nextBefore: Int?
    @State private var hasMore = false
    @State private var isLoadingMore = false
    @State private var expandedDays: Set<Date> = []
    @State private var error: ErrorText?

    private var days: [(day: Date, events: [HC2Event])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: events ?? []) { calendar.startOfDay(for: $0.time ?? .distantPast) }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0]!.sorted { $0.id > $1.id }) }
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            list.setColorGradient(.orange)
        } else {
            list
        }
    }

    private var list: some View {
        List {
            ForEach(days, id: \.day) { group in
                HcCollapsibleSection(title: LocalizedStringKey(group.day.formatted(date: .complete, time: .omitted)),
                                     isExpanded: Binding(
                                        get: { expandedDays.contains(group.day) },
                                        set: { if $0 { expandedDays.insert(group.day) } else { expandedDays.remove(group.day) } })) {
                    ForEach(group.events) { event in
                        HcDetailRow(title: names[event.token ?? ""] ?? event.token ?? "–", subtitle: lines(event)) {
                            HealthcheckStateTag(state: HcFormat.eventState(kind: event.kind?.rawValue, to: event.toState))
                        }
                    }
                }
            }
            if hasMore {
                Section {
                    Button { Task { await loadMore() } } label: {
                        if isLoadingMore { ProgressView() } else { Text("Load more") }
                    }
                    .disabled(isLoadingMore)
                }
            }
            Section {} footer: {
                Text("The list shows when an alarm was triggered, not whether delivery succeeded.")
            }
        }
        .overlay {
            if events == nil {
                ProgressView("Loading alarms…")
            } else if events?.isEmpty == true && !hasMore {   // a page of only silent events may hide older alarms
                ContentUnavailableView("No alarms yet", systemImage: "bell.slash")
            }
        }
        .navigationTitle("Alarm history")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
        .errorAlert($error)
    }

    private func lines(_ event: HC2Event) -> [String] {
        var lines: [String] = []
        if event.fromState?.nonBlank != nil || event.toState?.nonBlank != nil {
            lines.append("\(event.fromState?.nonBlank ?? "–") → \(event.toState?.nonBlank ?? "–")")
        }
        if let text = event.message?.nonBlank ?? event.reason?.nonBlank { lines.append(text) }
        if let time = HcFormat.time(event.time) { lines.append(time) }
        return lines
    }

    private func load() async {
        let api = session.api
        do {
            let page = try await ipv64Retrying { try await api.hc2.events(limit: 100) }
            if let list = try? await ipv64Retrying({ try await api.hc2.checks.list() }) {
                names = Dictionary(list.compactMap { c in c.name.map { (c.token, $0) } }, uniquingKeysWith: { a, _ in a })
            }
            events = page.items.filter { $0.silent != true }
            nextBefore = page.meta?.nextBefore
            hasMore = page.meta?.hasMore == true && nextBefore != nil
            if let first = days.first?.day { expandedDays = [first] }
        } catch is CancellationError {
        } catch {
            if events == nil { events = [] }
            self.error = ErrorText(error)
        }
    }

    private func loadMore() async {
        guard let before = nextBefore else { return }
        let api = session.api
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await ipv64Retrying { try await api.hc2.events(limit: 100, before: before) }
            events = (events ?? []) + page.items.filter { $0.silent != true }
            nextBefore = page.meta?.nextBefore
            hasMore = page.meta?.hasMore == true && nextBefore != nil
        } catch is CancellationError {
        } catch {
            self.error = ErrorText(error)
        }
    }
}
