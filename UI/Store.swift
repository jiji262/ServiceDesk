import SwiftUI

enum Order: String, CaseIterable {
    case standard = "默认顺序", cpu = "CPU 从高到低", rss = "驻留内存从高到低", name = "按名称"
}

struct Request: Identifiable {
    let row: Service
    let action: Operation
    let id = UUID()
}

@MainActor
final class Store: ObservableObject {
    @Published var rows = [Service]()
    @Published var scope: Scope = .personal
    @Published var query = ""
    @Published var order: Order = .standard
    @Published var selected: String?
    @Published var updated: Date?
    @Published var reading = false
    @Published var applying = false
    @Published var periodic = true
    @Published var request: Request?
    @Published var message: String?
    @Published var error: String?
    @Published var inspectionWarning: String?
    @Published var copied: String?
    @Published var editValue = ""
    @Published var rename: Service?
    @Published var names: [String:String] = UserDefaults.standard.dictionary(forKey:"displayNames") as? [String:String] ?? [:]

    func name(_ row: Service) -> String { names[row.id] ?? row.guide.name }

    func saveName(_ text: String, row: Service) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        names[row.id] = trimmed.isEmpty || trimmed == row.guide.name ? nil : String(trimmed.prefix(48))
        UserDefaults.standard.set(names, forKey:"displayNames")
        rename = nil
    }

    var filtered: [Service] {
        let input = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let items = scope.filter(rows).filter { $0.matches(input) || name($0).localizedCaseInsensitiveContains(input) }
        switch order {
        case .standard: return items
        case .cpu: return items.sorted { $0.cpu > $1.cpu }
        case .rss: return items.sorted { $0.rss > $1.rss }
        case .name: return items.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
        }
    }

    func choose(_ next: Scope) {
        scope = next
        query = ""
        order = .standard
        selected = filtered.first?.id
    }

    func refresh() {
        guard !reading, !applying, request == nil else { return }
        reading = true
        Task {
            defer { reading = false }
            do {
                let scan = try await Task.detached(priority:.utility) { try Inventory.snapshot() }.value
                let now = Date()
                rows = scan.observing(error == nil ? rows : [], at:now)
                inspectionWarning = scan.warning
                if !filtered.contains(where: { $0.id == selected }) { selected = filtered.first?.id }
                updated = now
                error = nil
            } catch { self.error = error.localizedDescription }
        }
    }

    func perform(_ request: Request) {
        guard !applying, !reading, scope.actions(for:request.row).contains(request.action) else { return }
        self.request = nil
        applying = true
        Task {
            do {
                let result = try await Task.detached {
                    try Controller().apply(request.action, to:request.row)
                }.value
                message = name(request.row) + "　" + result
            } catch { message = "未确认操作完成　" + error.localizedDescription }
            applying = false
            refresh()
        }
    }
}
