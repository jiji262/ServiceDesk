import Foundation

struct InventorySnapshot {
    let rows: [Service]
    let warning: String?
    let skipped: [String]

    init(rows: [Service], warning: String?, skipped: [String] = []) {
        self.skipped = skipped
        self.warning = warning
        self.rows = rows.map { row in
            var item = row
            item.inspectionAvailable = warning == nil
            return item
        }
    }

    func observing(_ previous: [Service], at now: Date) -> [Service] {
        let old = Dictionary(grouping:previous, by:\.id)
        return rows.map { row in
            var item = row
            item.observe(previous:old[row.id]?.first, at:now)
            return item
        }
    }
}

private final class RegistryBatch: @unchecked Sendable {
    let targets: [String]
    private let lock = NSLock()
    private var values = [String:Registration]()
    init(_ targets: [String]) { self.targets = targets }
    func read() -> [Registration] {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 4
        for target in Set(targets) {
            queue.addOperation { [self] in
                let state = Registration.inspect(target)
                lock.withLock { values[target] = state }
            }
        }
        queue.waitUntilAllOperationsAreFinished()
        return targets.map { values[$0] ?? Registration() }
    }
}

enum Inventory {
    static let personal = NSHomeDirectory() + "/Library/LaunchAgents"
    static let roots = [personal, "/Library/LaunchAgents", "/Library/LaunchDaemons"]

    static func jobs(skipped: inout [String]) throws -> [Job] {
        var result = [Job]()
        for folder in roots where FileManager.default.fileExists(atPath: folder) {
            let names = try FileManager.default.contentsOfDirectory(atPath: folder)
            for name in names where name.hasSuffix(".plist") {
                let path = folder + "/" + name
                do { result.append(try Job.read(path)) } catch { skipped.append(path) }
            }
        }
        return result
    }

    static func scan() throws -> [Service] { try snapshot().rows }

    static func snapshot() throws -> InventorySnapshot {
        var skipped = [String]()
        let configs = try jobs(skipped:&skipped)
        let duplicates = Dictionary(grouping: configs, by: \.target)
        let domains = Set(configs.map(\.domain))
        let policies = Dictionary(uniqueKeysWithValues: domains.map { ($0, Registration.overrides($0)) })
        let loaded = RegistryBatch(configs.map(\.target)).read()
        let table = try ProcessTable.capture()
        let runs = Result { try Launcher.list() }
        let managed = Launcher.resolve(runs, in:table)
        var rows = zip(configs, loaded).map { job, registration in
            let family = table.family(registration.pid)
            let policy = policies[job.domain] ?? nil
            let kind: Kind = job.isUser ? .personal : job.system ? .daemon : .shared
            return Service(id: job.file, kind: kind, guide: job.info, members: family, job: job,
                           registration: registration, disabled: policy.map { $0[job.label] ?? job.disabled },
                           networkKnown: table.networkAvailable, conflict: duplicates[job.target]?.count != 1 ||
                           (registration.loaded == true && !registration.matches(job)))
        }
        rows += managed.services
        let excluded = Set(rows.flatMap { $0.members.map(\.pid) })
        rows += otherServices(table, excluded: excluded)
        rows.sort { a, b in
            if a.running != b.running { return a.running }
            if a.kind != b.kind { return rank(a.kind) < rank(b.kind) }
            if a.guide.name == b.guide.name { return a.id < b.id }
            return a.guide.name.localizedStandardCompare(b.guide.name) == .orderedAscending
        }
        var roots = ProjectRoots()
        for i in rows.indices {
            rows[i].projectRoot = roots.resolve(rows[i])
            rows[i].diagnose()
        }
        let network = table.networkAvailable ? nil : "无法读取 TCP 连接，已暂停残留判断。"
        return InventorySnapshot(rows:rows,warning:managed.warning ?? network,skipped:skipped.sorted())
    }

    private static func rank(_ k: Kind) -> Int {
        [.personal, .shared, .daemon, .developer, .application, .apple].firstIndex(of: k) ?? 0
    }

    private static func otherServices(_ table: ProcessTable, excluded: Set<Int32>) -> [Service] {
        var rows = [Service]()
        for p in table.items.values where !excluded.contains(p.pid) && p.pid > 1 && p.pid != getpid() {
            if let row = extra(p, table: table) { rows.append(row) }
        }
        return rows
    }

    private static func extra(_ p: ProcessRow, table: ProcessTable) -> Service? {
        if let guide = Extras.known[p.binary] {
            let kind: Kind = p.path.hasPrefix("/System/") || p.path.hasPrefix("/usr/") ? .apple : .application
            return Service(id: "app-\(p.pid)", kind: kind, guide: guide, members: [p], networkKnown: table.networkAvailable)
        }
        if p.user == getuid() && p.parent == 1 && p.path.hasPrefix("/Applications/") {
            let name = String(p.path.dropFirst("/Applications/".count).prefix(while: { $0 != "/" }))
            let guide = Guide(name:(name as NSString).deletingPathExtension, purpose:"应用主进程，资源数据仅统计该进程。",
                              impact:"先保存工作，再从应用中退出。登录权限可在系统设置中管理。", icon:"macwindow")
            return Service(id:"app-\(p.pid)", kind:.application, guide:guide, members:[p], networkKnown:table.networkAvailable)
        }
        guard !p.sockets.ports.isEmpty, p.user == getuid(), !p.path.hasPrefix("/System/") else { return nil }
        return Extras.listener(p, table: table)
    }
}
