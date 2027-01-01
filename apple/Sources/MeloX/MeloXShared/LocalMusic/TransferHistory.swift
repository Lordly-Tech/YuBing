import SwiftUI

@MainActor @Observable
final class TransferHistory {
    enum Kind: String, Codable {
        case file, folder, lyrics, wifi, watch
        var symbol: String {
            switch self {
            case .file: "music.note"
            case .folder: "folder"
            case .lyrics: "quote.bubble"
            case .wifi: "wifi"
            case .watch: "applewatch"
            }
        }
    }
    enum Phase: String, Codable {
        case waiting, preparing, sending, completed, failed, interrupted
        var active: Bool { self == .waiting || self == .preparing || self == .sending }
    }
    struct Entry: Identifiable, Codable {
        let id: UUID
        let date: Date
        let kind: Kind
        let name: String
        var phase: Phase
        var detail: String?
        var count = 0
        var fraction: Double?
        var hitLimit: Bool?
    }

    private let key = "yubing.transferHistory.v1"
    private let defaults: UserDefaults
    private(set) var entries: [Entry] = []
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init(defaults: UserDefaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key), let old = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = old.map { item in
                var entry = item
                if entry.phase.active { entry.phase = .interrupted }
                return entry
            }
            save()
        }
    }

    @discardableResult
    func enqueue(_ kind: Kind, _ names: [String]) -> [UUID] {
        let batch = names.map { Entry(id: UUID(), date: Date(), kind: kind, name: $0, phase: .waiting) }
        entries.insert(contentsOf: batch, at: 0)
        save()
        return batch.map(\.id)
    }

    func fail(_ id: UUID, _ error: Error) {
        if error is ImportLimitReached, let index = entries.firstIndex(where: { $0.id == id }) {
            entries[index].hitLimit = true
        }
        update(id, .failed, detail: error.localizedDescription)
    }

    func update(_ id: UUID, _ phase: Phase, detail: String? = nil, count: Int? = nil, fraction: Double? = nil) {
        guard let index = entries.firstIndex(where: { $0.id == id }), entries[index].phase.active else { return }
        if entries[index].phase == phase, entries[index].detail == detail,
           entries[index].fraction == fraction, count == nil || entries[index].count == count { return }
        entries[index].phase = phase
        entries[index].detail = detail
        if let count { entries[index].count = count }
        entries[index].fraction = fraction
        scheduleSave()
    }

    func clearFinished() {
        entries.removeAll { !$0.phase.active }
        save()
    }

    private func scheduleSave() {
        guard saveTask == nil else { return }
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            self?.saveTask = nil
            self?.save()
        }
    }

    func save() {
        // Keep all pending work, even when a batch is larger than the history limit.
        var finished = 0
        let recent = entries.filter { entry in
            if entry.phase.active { return true }
            finished += 1
            return finished <= 300
        }
        if recent.count != entries.count { entries = recent }
        if let data = try? JSONEncoder().encode(recent) { defaults.set(data, forKey: key) }
    }
}

struct TransferHistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            TransferHistoryView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("ui.common.done") { dismiss() }.accessibilityIdentifier("history-done")
                    }
                }
        }
    }
}

struct TransferHistoryView: View {
    @Environment(LibraryStore.self) private var library
    @State private var confirmClear = false

    var body: some View {
        let history = library.transfers
        let active = history.entries.filter { $0.phase.active }
        let finished = history.entries.filter { !$0.phase.active }
        List {
            if finished.contains(where: { $0.hitLimit == true }), !ProStore.shared.isPro {
                NavigationLink { ProView() } label: {
                    Label("ui.pro.name", systemImage: "record.circle").foregroundStyle(.tint)
                }
            }
            if !active.isEmpty {
                Section(L10n.format("ui.transfer.active", active.count)) {
                    ForEach(active) { row($0) }
                }
            }
            if !finished.isEmpty {
                Section("ui.transfer.recent") {
                    ForEach(finished) { row($0) }
                }
            }
        }
        .overlay {
            if history.entries.isEmpty { ContentUnavailableView("ui.transfer.empty", systemImage: "clock.arrow.circlepath") }
        }
        .navigationTitle("ui.transfer.history")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !finished.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("ui.transfer.clear", systemImage: "trash") { confirmClear = true }
                        .confirmationDialog("ui.transfer.clear", isPresented: $confirmClear, titleVisibility: .visible) {
                            Button("ui.transfer.clear") { history.clearFinished() }
                        }
                }
            }
        }
    }

    private func row(_ entry: TransferHistory.Entry) -> some View {
        HStack(spacing: 14) {
            Image(systemName: entry.kind.symbol).font(.title3).foregroundStyle(.tint).frame(width: 30)
            VStack(alignment: .leading, spacing: 5) {
                Text(entry.name).font(.body.weight(.semibold)).lineLimit(2)
                HStack {
                    Text(L10n.string("ui.transfer.phase." + entry.phase.rawValue))
                    if entry.count > 0 { Text(L10n.format("ui.transfer.scanned", entry.count)) }
                    if let fraction = entry.fraction { Text(fraction, format: .percent.precision(.fractionLength(0))) }
                }.font(.caption).foregroundStyle(entry.phase == .failed ? Color.red : Color.secondary)
                if let detail = entry.detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
                Text(entry.date.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                if let fraction = entry.fraction { ProgressView(value: fraction) }
            }
            Spacer(minLength: 0)
            if entry.phase.active && entry.phase != .waiting && entry.fraction == nil { ProgressView() }
            if entry.phase == .completed { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint) }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}
