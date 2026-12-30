import Foundation

enum Scope: String, CaseIterable, Identifiable {
    case overview = "概览", favorites = "收藏", attention = "需要关注", ports = "监听端口"
    case projects = "项目", history = "操作历史", brew = "Homebrew", containers = "Docker"
    case all = "全部服务", live = "运行中", review = "清理候选", disabled = "已禁用"
    case residue = "疑似残留", observing = "观察中", managed = "托管中"
    case personal = "用户启动项", timed = "定时任务", developer = "开发服务"
    case third = "第三方应用", apple = "系统组件"

    var id: Self { self }
    var isInspection: Bool { [.residue, .observing, .managed].contains(self) }
    var icon: String {
        switch self {
        case .overview: return "house"
        case .favorites: return "star"
        case .attention: return "exclamationmark.triangle"
        case .ports: return "network"
        case .projects: return "folder"
        case .history: return "clock.arrow.circlepath"
        case .brew: return "mug"
        case .containers: return "shippingbox"
        case .all: return "square.grid.2x2"
        case .live: return "waveform.path.ecg"
        case .review: return "checklist"
        case .residue, .observing: return "magnifyingglass.circle"
        case .managed: return "timer"
        case .disabled: return "pause.circle"
        case .personal: return "person.crop.circle"
        case .timed: return "clock"
        case .developer: return "chevron.left.forwardslash.chevron.right"
        case .third: return "app.dashed"
        case .apple: return "apple.logo"
        }
    }

    func actions(for row: Service) -> [Operation] {
        self == .brew || self == .containers || (isInspection && row.managed == nil) ? [] : row.operations
    }

    func includes(_ row: Service) -> Bool {
        switch self {
        case .overview, .history: return false
        case .favorites: return row.favorite
        case .attention: return !row.alerts.isEmpty
        case .projects: return !row.projectName.isEmpty
        case .ports: return row.networkKnown && !row.ports.isEmpty
        case .brew: return row.job?.label.hasPrefix("homebrew.mxcl.") == true
        case .containers: return !row.containers.isEmpty
        case .all: return true
        case .live: return row.running
        case .review:
            guard row.running, row.networkKnown, row.active == 0, !row.conflict, !row.guide.protected, !row.important else { return false }
            return row.reclaimable || (row.guide.optional && !row.temporary)
        case .managed: return row.managed != nil
        case .residue: return row.suspect
        case .observing: return row.monitored && !row.suspect
        case .disabled: return row.disabled == true
        case .personal: return row.kind == .personal
        case .timed: return row.job?.timed == true
        case .developer: return row.kind == .developer
        case .third: return [.shared,.daemon,.application].contains(row.kind)
        case .apple: return row.kind == .apple
        }
    }

    func filter(_ rows: [Service], query: String = "") -> [Service] {
        let matches = rows.filter { includes($0) && $0.matches(query) }
        if self == .managed { return matches.sorted { ($0.managed?.remaining ?? 0) < ($1.managed?.remaining ?? 0) } }
        if self == .residue || self == .observing {
            return matches.sorted { ($0.quietSeconds ?? 0) > ($1.quietSeconds ?? 0) }
        }
        if self == .review { return matches.filter(\.reclaimable) + matches.filter { !$0.reclaimable } }
        return matches
    }
}
