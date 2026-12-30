import Foundation

extension String {
    var tr: String { NSLocalizedString(self, comment: "") }
}

struct Annotation: Codable, Equatable {
    var name = ""
    var purpose = ""
    var impact = ""
    var project = ""
    var icon = ""
    var category = ""
    var dependencies = [String]()
    var favorite = false
    var important = false
    var httpPorts = [Int]()
}

struct Preferences: Codable {
    var version = 1
    var rules = [String:Annotation]()
    var cpu = 80
    var memory = 2048

    static func decode(_ data: Data) throws -> Preferences {
        guard data.count <= 2_000_000 else { throw DeskError("配置文件过大".tr) }
        let p = try JSONDecoder().decode(Self.self, from:data)
        guard p.version == 1, (1...10000).contains(p.cpu), (1...1000000).contains(p.memory),
              p.rules.count <= 2000, p.rules.values.allSatisfy({ rule in
                  [rule.name,rule.project,rule.purpose,rule.impact,rule.icon,rule.category].allSatisfy { $0.count <= 500 } &&
                  rule.dependencies.count <= 100 && rule.httpPorts.count <= 65535 && rule.httpPorts.allSatisfy { (1...65535).contains($0) }
              }) else { throw DeskError("无效的配置文件".tr) }
        return p
    }
}

extension Service {
    var annotationKey: String {
        if let job { return job.file }
        let path = members.first?.path ?? binary
        let parts = [kind.rawValue,path,project,folder,script,managed?.command ?? ""]
        return parts.map { "\($0.utf8.count):\($0)" }.joined()
    }
    var addresses: [String] {
        let processes = kind == .developer && managed == nil ? Array(members.prefix(1)) : members
        return Set(processes.flatMap { $0.sockets.addresses }).sorted()
    }
    var sortedPID: Int32 { pid ?? 0 }
    var firstPort: Int { ports.first ?? 0 }
    var idleOrder: Int { managed?.remaining ?? Int(quietSeconds ?? 0) }
    var startOrder: Date { members.first?.started ?? .distantPast }
    var stateLabel: String {
        status.tr + (disabled == true && registration.loaded == true ? " · " + "自启已禁用".tr : "")
    }
    mutating func annotate(_ rule: Annotation) {
        displayName = rule.name.isEmpty ? guide.name.tr : rule.name
        favorite = rule.favorite
        important = rule.important
        customIcon = rule.icon
        category = rule.category
        purpose = rule.purpose.isEmpty ? guide.purpose.tr : rule.purpose
        projectName = rule.project.isEmpty ? projectRoot : rule.project
    }
    mutating func diagnose() {
        if conflict { alerts.append("启动配置冲突".tr) }
        guard let job else { return }
        if registration.loaded == nil || disabled == nil { alerts.append("无法核对启动状态".tr) }
        if let code = registration.exit, !["0","(never exited)"].contains(code) {
            alerts.append("上次退出异常".tr + ": " + code)
        }
        for path in [job.executable,job.script,job.workingDir] where path.hasPrefix("/") && !FileManager.default.fileExists(atPath:path) {
            alerts.append("路径不存在或无权访问".tr + ": " + path)
        }
    }
}

struct ProjectRoots {
    private var cache = [String:String]()
    mutating func resolve(_ row: Service) -> String {
        if let run = row.managed { return run.project }
        let path = !row.project.isEmpty ? row.project : !row.folder.isEmpty ? row.folder : (row.script as NSString).deletingLastPathComponent
        guard path.hasPrefix("/"), path != "/", path != NSHomeDirectory() else { return "" }
        if let old = cache[path] { return old }
        var url = URL(fileURLWithPath:path,isDirectory:true)
        var result = path
        for _ in 0..<8 where url.path != "/" && url.path != NSHomeDirectory() {
            if [".git","Package.swift","package.json","pyproject.toml","Cargo.toml","go.mod"].contains(where:{ FileManager.default.fileExists(atPath:url.appendingPathComponent($0).path) }) {
                result = url.path
                break
            }
            url.deleteLastPathComponent()
        }
        cache[path] = result
        return result
    }
}

struct Sample: Identifiable {
    let id: Date
    let cpu: Double
    let mib: Double
    let connections: Int?
    let segment: Int
}

struct Timeline {
    var samples = [Sample]()
    private var runs = [(Date,Int)]()
    private var birth: UInt64?
    private var highSince: Date?
    private var segment = 0
    private var interrupted = false
    mutating func record(_ service: inout Service, at date: Date, limits: Preferences) {
        if let count = service.registration.runs.flatMap(Int.init) {
            runs.removeAll { date.timeIntervalSince($0.0) > 300 }
            if let last = runs.last, last.1 > count { runs.removeAll() }
            runs.append((date,count))
            if let first = runs.first, count - first.1 >= 5, service.job?.timed == false {
                service.alerts.append("5 分钟内启动至少 5 次".tr)
            }
        }
        while let first = samples.first, date.timeIntervalSince(first.id) > 86400 || samples.count >= 5760 { samples.removeFirst() }
        guard let root = service.members.first else { interrupted = true; highSince = nil; return }
        if let previous = samples.last, previous.id >= date { samples.removeAll(); runs.removeAll(); interrupted = true }
        if interrupted || root.birth != birth || samples.last.map({ date.timeIntervalSince($0.id) > IdleObservation.maxGap }) == true {
            segment += 1
            highSince = nil
        }
        if let previous = samples.last, (previous.connections != nil) != service.networkKnown { segment += 1 }
        interrupted = false
        birth = root.birth
        let mib = Double(service.rss) / 1048576
        if service.cpu >= Double(limits.cpu) || mib >= Double(limits.memory) {
            highSince = highSince ?? date
            if let since = highSince, date.timeIntervalSince(since) >= 60 { service.alerts.append("持续高占用".tr) }
        } else { highSince = nil }
        samples.append(Sample(id:date,cpu:service.cpu,mib:mib,connections:service.networkKnown ? service.active : nil,segment:segment))
    }
}

struct Activity: Identifiable, Codable {
    var id = UUID()
    var date = Date()
    let title: String
    let detail: String
    var failed = false
}
