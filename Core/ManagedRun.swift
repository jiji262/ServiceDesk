import Foundation

struct ManagedRun: Decodable {
    let id: String
    let pid: Int32
    let checkPID: Int32?
    let project: String
    let command: String
    let started: String
    let remaining: Int
    let ports: [Int]
    let servicePorts: [Int]?
    let checkPorts: [Int]?

    enum CodingKeys: String, CodingKey {
        case id, pid, project, command, started, remaining, ports
        case checkPID = "check_pid", servicePorts = "service_ports", checkPorts = "check_ports"
    }

    var startDate: Date? { ISO8601DateFormatter().date(from:started) }

    func secondsLeft(at date: Date, updated: Date?) -> Int {
        max(0,remaining - max(0,Int(date.timeIntervalSince(updated ?? date))))
    }

    private var valid: Bool {
        guard id.range(of:"^[a-f0-9]{16}\\z", options:.regularExpression) != nil,
              pid > 1, project.hasPrefix("/"), startDate != nil, !command.isEmpty else { return false }
        if let checkPID, checkPID <= 1 || checkPID == pid { return false }
        if servicePorts != nil || checkPorts != nil {
            guard let servicePorts, let checkPorts, Set(servicePorts + checkPorts) == Set(ports) else { return false }
        }
        return (0...Int(Int32.max)).contains(remaining) && ports.allSatisfy { (1...65535).contains($0) }
    }

    static func decode(_ text: String) throws -> [ManagedRun] {
        let rows = try JSONDecoder().decode([ManagedRun].self,from:Data(text.utf8))
        let pids = rows.map(\.pid) + rows.compactMap(\.checkPID)
        guard Set(rows.map(\.id)).count == rows.count, Set(pids).count == pids.count,
              rows.allSatisfy(\.valid) else { throw DeskError("托管记录不完整，请刷新后重试。") }
        return rows
    }

    func sameTask(as other: Self) -> Bool {
        id == other.id && pid == other.pid && checkPID == other.checkPID && started == other.started &&
        project == other.project && command == other.command && ports == other.ports &&
        servicePorts == other.servicePorts && checkPorts == other.checkPorts
    }

    private func owner(in table: ProcessTable) -> ProcessRow? {
        guard let root = table.items[pid], root.group == pid, root.user == getuid(), root.birth != nil,
              let guardian = table.items[root.parent], guardian.pid > 1, guardian.user == getuid(),
              let registered = startDate, let actual = root.started else { return nil }
        // 启动器的时间戳精确到秒，主进程在登记之后启动。
        guard abs(actual.timeIntervalSince(registered)) <= Local.timeout else { return nil }
        if let checkPID {
            guard let check = table.items[checkPID], check.group == checkPID, check.parent == guardian.pid,
                  check.user == getuid(), check.birth != nil else { return nil }
        }
        let prefix = guardian.arguments().prefix(5)
        guard prefix.contains(Launcher.file) || prefix.contains(Launcher.source) else { return nil }
        return root
    }

    func service(in table: ProcessTable) -> Service? {
        guard let root = owner(in:table) else { return nil }
        let related = table.items.values.filter { p in
            guard p.user == getuid(), p.pid != pid, let group = p.group else { return false }
            return group == pid || group == checkPID
        }.sorted { $0.pid < $1.pid }
        let name = (project as NSString).lastPathComponent
        let guide = Guide(name:name.isEmpty ? command : name, purpose:"由 with-test-service 托管，结束或到期时自动回收。",
                          impact:"停止会中断本次命令、关联测试和同组子进程。",icon:"timer")
        var row = Service(id:"run-" + id,kind:.developer,guide:guide,members:[root] + related,
                          directory:root.cwd,networkKnown:table.networkAvailable,project:project,
                          parentName:"with-test-service", managed:self)
        row.entry = Job.entry(root.arguments(),root:row.folder)
        return row
    }
}

struct ManagedSnapshot {
    let services: [Service]
    let warning: String?
}

enum Launcher {
    static let file = NSHomeDirectory() + "/.local/bin/with-test-service"
    static let source = NSHomeDirectory() + "/.local/lib/with-test-service/with-test-service"
    static let extensionSeconds = 30 * 60

    private static func invoke(_ args: [String]) throws -> String {
        let url = URL(fileURLWithPath:file).resolvingSymlinksInPath()
        guard url.path == source, FileManager.default.isExecutableFile(atPath:source) else {
            throw DeskError("未找到已安装的 with-test-service，无法核对托管状态。")
        }
        let result = Local.run(source,args,timeout:args.first == "stop" ? 15 : Local.timeout)
        guard result.ok else { throw DeskError("启动工具未确认请求，请刷新后复查。") }
        return result.text
    }

    static func list() throws -> [ManagedRun] {
        try ManagedRun.decode(invoke(["list","--json"]))
    }

    static func unmanaged(_ member: ProcessRow, among runs: [ManagedRun]) -> Bool {
        guard let group = member.group, group > 1 else { return false }
        return !runs.contains { run in
            run.pid == group || run.checkPID == group || run.pid == member.pid || run.checkPID == member.pid
        }
    }

    static func resolve(_ runs: Result<[ManagedRun], Error>, in table: ProcessTable) -> ManagedSnapshot {
        do {
            let items = try runs.get()
            let rows = items.compactMap { $0.service(in:table) }
            let warning = rows.count == items.count ? nil : "部分托管任务已结束或身份变化，请刷新后复查。"
            return ManagedSnapshot(services:rows,warning:warning)
        } catch {
            let reason = (error as? DeskError)?.errorDescription?.tr ?? "无法解析结果".tr
            return ManagedSnapshot(services:[],warning:reason + " · " + "已暂停残留判定".tr)
        }
    }

    static func apply(_ operation: Operation, to old: Service) throws -> String {
        guard let initial = old.managed, let fresh = try list().first(where: { $0.id == initial.id }),
              initial.sameTask(as:fresh), let live = fresh.service(in:try ProcessTable.capture()),
              old.sameProcesses(as:live), fresh.remaining > 0 else {
            throw DeskError("任务已结束或进程发生变化，请刷新后重新确认。")
        }
        switch operation {
        case .finishRun:
            guard live.networkKnown, live.active <= old.active else {
                throw DeskError("连接数增加或无法核对，已取消停止。")
            }
            _ = try invoke(["stop",fresh.id])
            return "已通过启动工具停止本次任务。"
        case .extendRun:
            guard fresh.remaining <= Int(Int32.max) - extensionSeconds else { throw DeskError("续期会超过启动工具的时限。") }
            _ = try invoke(["renew", fresh.id, "--ttl", String(fresh.remaining + extensionSeconds)])
            return "已延长 30 分钟。"
        default:
            throw DeskError("托管任务不支持此操作。")
        }
    }
}
