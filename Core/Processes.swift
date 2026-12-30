import Foundation

struct ProcessRow {
    let pid: Int32
    let parent: Int32
    let user: UInt32
    let cpu: Double
    let rss: UInt64
    let uptime: String
    let path: String
    let birth: UInt64?
    let footprint: UInt64?
    let started: Date?
    let group: Int32?
    let sockets: TCP

    init?(_ line: Substring, sockets: [Int32:TCP]) {
        let f = line.split(maxSplits: 6, whereSeparator: \.isWhitespace)
        guard f.count == 7, let id = Int32(f[0]), let owner = UInt32(f[2]),
              let pp = Int32(f[1]), let percent = Double(f[3]), let kb = UInt64(f[4]) else { return nil }
        pid = id
        user = owner
        parent = pp
        cpu = percent
        rss = kb * 1024
        uptime = String(f[5])
        path = String(f[6])
        self.sockets = sockets[id] ?? TCP()
        let info = owner == getuid() ? Self.metadata(id) : nil
        started = info.map { Date(timeIntervalSince1970:Double($0.pbi_start_tvsec)) }
        group = info.map { Int32($0.pbi_pgid) }
        var usage = rusage_info_v2()
        let result = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(id, RUSAGE_INFO_V2, $0)
            }
        }
        birth = result == 0 ? usage.ri_proc_start_abstime : nil
        footprint = result == 0 ? usage.ri_phys_footprint : nil
    }

    private static func metadata(_ pid: Int32) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return info
    }

    var binary: String { (path as NSString).lastPathComponent }
    var cwd: String {
        var record = proc_vnodepathinfo()
        let size = Int32(MemoryLayout.size(ofValue: record))
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &record, size) == size else { return "" }
        return withUnsafeBytes(of: record.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    // 只读取待识别的当前用户进程的 argv，不解析后续环境变量或展示整段命令行。
    func arguments() -> [String] {
        guard user == getuid() else { return [] }
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var length = 0
        guard sysctl(&mib, 3, nil, &length, nil, 0) == 0, length > 4, length <= 2_097_152 else { return [] }
        var bytes = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 3, &bytes, &length, nil, 0) == 0, length > 4 else { return [] }
        let argc = bytes.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        guard argc > 0, let end = bytes[4..<length].firstIndex(of: 0) else { return [] }
        var remaining = bytes[end..<length].drop(while: { $0 == 0 })
        var result = [String]()
        while result.count < min(argc, 32), let i = remaining.firstIndex(of: 0) {
            result.append(String(decoding: remaining[..<i], as: UTF8.self))
            remaining = remaining[(i + 1)...]
        }
        return result
    }
}

struct ProcessTable {
    let items: [Int32:ProcessRow]
    let networkAvailable: Bool

    private let children: [Int32: [ProcessRow]]

    init(items: [Int32: ProcessRow], networkAvailable: Bool) {
        self.items = items
        self.networkAvailable = networkAvailable
        children = Dictionary(grouping: items.values, by: \.parent)
    }

    static func capture() throws -> Self {
        let ps = Local.run("/bin/ps", ["-Aww","-o","pid=,ppid=,uid=,pcpu=,rss=,etime=,comm="])
        guard ps.ok else { throw DeskError("无法读取进程列表，请稍后刷新。") }
        let output = Local.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-FpnT"])
        let tcp = TCP.parse(output.text)
        var rows = [Int32: ProcessRow]()
        for line in ps.text.split(separator:"\n") {
            if let row = ProcessRow(line, sockets: tcp) { rows[row.pid] = row }
        }
        guard rows[1] != nil else { throw DeskError("系统进程格式无法识别。") }
        return Self(items: rows, networkAvailable: output.ok && !tcp.isEmpty)
    }

    func family(_ pid: Int32?) -> [ProcessRow] {
        guard let pid, let root = items[pid] else { return [] }
        var result = [root]
        var seen = Set([pid])
        var i = 0
        while i < result.count {
            let parent = result[i].pid
            result += children[parent, default: []].filter { seen.insert($0.pid).inserted }
            i += 1
        }
        return result
    }
}
