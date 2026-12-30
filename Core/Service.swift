import Foundation

enum Kind: String {
    case personal = "用户启动项", shared = "共享启动项", daemon = "系统级守护程序"
    case developer = "开发服务", application = "应用进程", apple = "macOS"
}

struct Service: Identifiable {
    let id: String
    let kind: Kind
    let guide: Guide
    let members: [ProcessRow]
    var job: Job?
    var registration = Registration()
    var disabled: Bool?
    var entry = ""
    var directory = ""
    var temporary = false
    var networkKnown = true
    var conflict = false
    var inspectionAvailable = true
    var observation: IdleObservation?
    var project = ""
    var parentName: String?
    var managed: ManagedRun?
    var alerts = [String]()
    var projectRoot = ""
    var displayName = ""
    var projectName = ""
    var favorite = false
    var important = false
    var containers = [String]()
    var customIcon = ""
    var category = ""
    var purpose = ""
    var pid: Int32? { job == nil ? members.first?.pid : registration.pid }
    var running: Bool { pid != nil }
    var label: String { job?.label ?? members.first?.binary ?? "" }
    var binary: String { job?.binary ?? members.first?.binary ?? "" }
    var script: String { job?.script ?? entry }
    var folder: String { job?.workingDir ?? directory }
    var cpu: Double { members.reduce(0) { $0 + $1.cpu } }
    var rss: UInt64 { members.reduce(0) { $0 + $1.rss } }
    var footprint: UInt64? {
        guard !members.isEmpty, members.allSatisfy({ $0.footprint != nil }) else { return nil }
        return members.compactMap(\.footprint).reduce(0, +)
    }
    var ports: [Int] {
        if let managed { return managed.ports }
        if kind == .developer { return members.first?.sockets.ports.sorted() ?? [] }
        return Set(members.flatMap { $0.sockets.ports }).sorted()
    }
    var active: Int { members.reduce(0) { $0 + $1.sockets.active } }
    var external: Bool { members.contains { $0.sockets.external } }
    var portText: String {
        guard networkKnown else { return "未知" }
        return ports.isEmpty ? "—" : ports.map(String.init).joined(separator: ", ")
    }
    var reclaimable: Bool {
        temporary && monitored && (members.first?.group ?? 0) > 1
    }
    var status: String {
        if managed != nil { return "托管中" }
        if running { return "运行中" }
        if registration.loaded == nil { return "未知" }
        if registration.loaded == false { return disabled == true ? "已禁用" : "未加载" }
        if registration.pending { return "等待调度" }
        if job?.timed == true { return "定时等待" }
        if job?.loginStart == true { return "已退出" }
        return "待命"
    }
    var allowText: String {
        guard job != nil else { return "不适用" }
        guard let disabled else { return "未知" }
        return disabled ? "已禁用" : "允许"
    }
    func matches(_ text: String) -> Bool {
        if text.isEmpty { return true }
        let parts = text.split(separator:":",maxSplits:1,omittingEmptySubsequences:false)
        let value = String(parts.last ?? "")
        let number = Int(value)
        let pidMatch = pid.map { Int($0) == number } == true || members.contains { Int($0.pid) == number }
        let portMatch = number.map(ports.contains) == true
        if parts.count == 2 {
            switch parts[0].lowercased() {
            case "port": return portMatch
            case "pid": return pidMatch
            case "project": return [projectName,projectRoot,project,folder].contains { $0.localizedCaseInsensitiveContains(value) }
            case "status":
                switch value.lowercased() {
                case "running": return running
                case "stopped": return !running && registration.loaded != nil
                case "disabled": return disabled == true
                case "error": return !alerts.isEmpty
                default: return status == value || status.tr.localizedCaseInsensitiveCompare(value) == .orderedSame
                }
            default: break
            }
        }
        if parts.count == 1 && number != nil { return pidMatch || portMatch || managed?.id == text }
        if let managed, managed.id.localizedCaseInsensitiveContains(text) { return true }
        let fields = [displayName, category, purpose, projectName, projectRoot, guide.name, guide.purpose, label, binary, script, folder, project, status, status.tr, job?.file ?? ""] + containers + alerts + addresses
        return text.isEmpty || fields.contains { $0.localizedCaseInsensitiveContains(text) } ||
            members.contains { String($0.pid) == text || $0.binary.localizedCaseInsensitiveContains(text) }
    }
}

func memoryText(_ bytes: UInt64) -> String {
    let mib = Double(bytes) / 1_048_576
    return mib >= 1024 ? String(format: "%.2f GiB", mib / 1024) : String(format: "%.1f MiB", mib)
}
