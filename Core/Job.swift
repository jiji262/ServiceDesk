import Foundation

struct DeskError: LocalizedError {
    let errorDescription: String?
    init(_ reason: String) { errorDescription = reason }
}

struct Job: Equatable {
    let file: String
    let label: String
    let binary: String
    let script: String
    let executable: String
    let workingDir: String
    let logs: [String]
    let schedule: String
    let domain: String
    let disabled: Bool
    let loginStart: Bool
    let timed: Bool
    let configID: Data
    let invocation: Data
    var info: Guide { Catalog.lookup(label, entry: script) }
    var target: String { domain + "/" + label }
    var isUser: Bool { file.hasPrefix(FileManager.default.homeDirectoryForCurrentUser.path + "/Library/LaunchAgents/") }
    var system: Bool { domain == "system" }

    init(config: [String: Any], file: String) throws {
        guard let key = config["Label"] as? String, Self.valid(key) else { throw DeskError("无有效标识") }
        let args = config["ProgramArguments"] as? [String] ?? []
        guard let tool = config["Program"] as? String ?? args.first, !tool.isEmpty else { throw DeskError("无启动程序") }
        self.file = file
        label = key
        executable = tool
        binary = URL(fileURLWithPath: tool).lastPathComponent
        workingDir = config["WorkingDirectory"] as? String ?? ""
        logs = ["StandardOutputPath", "StandardErrorPath"].compactMap { config[$0] as? String }.filter { $0.hasPrefix("/") }
        invocation = Self.signature(tool, args.isEmpty ? [tool] : args, workingDir)
        script = Self.entry(args, root: workingDir)
        disabled = config["Disabled"] as? Bool ?? false
        let daemon = file.hasPrefix("/Library/LaunchDaemons/")
        let session = config["LimitLoadToSessionType"]
        let background = session as? String == "Background" || session as? [String] == ["Background"]
        domain = daemon ? "system" : (background ? "user/" : "gui/") + String(getuid())
        let keep = config["KeepAlive"]
        let persistent = (keep as? Bool == true) || keep is [String:Any]
        loginStart = persistent || config["RunAtLoad"] as? Bool == true
        timed = config["StartInterval"] != nil || config["StartCalendarInterval"] != nil
        schedule = Self.trigger(config, persistent: persistent, login: loginStart)
        configID = try Self.digest(config)
    }

    static func valid(_ name: String) -> Bool {
        name.range(of: "^[a-zA-Z0-9_][a-zA-Z0-9.@_-]*\\z", options: .regularExpression) != nil
    }

    static func entry(_ args: [String], root: String) -> String {
        let suffixes = ["js", "cjs", "mjs", "ts", "py", "sh", "command", "rb", "pl"]
        for s in args.dropFirst() {
            if ["-c", "-e", "--eval"].contains(s) { break }
            guard !s.hasPrefix("-"), !s.contains("://"), suffixes.contains((s as NSString).pathExtension) else { continue }
            if s.hasPrefix("/") { return s }
            if !root.isEmpty { return (root as NSString).appendingPathComponent(s) }
            return s
        }
        return ""
    }

    private static func trigger(_ config: [String: Any], persistent: Bool, login: Bool) -> String {
        if let seconds = config["StartInterval"] as? Int {
            return seconds % 60 == 0 ? String(format:"每 %ld 分钟".tr,seconds / 60) : String(format:"每 %ld 秒".tr,seconds)
        }
        let cal = config["StartCalendarInterval"]
        if let single = cal as? [String:Int] { return calendar(single) }
        if let items = cal as? [[String:Int]] { return items.map(calendar).joined(separator: "、".tr) }
        if config["WatchPaths"] != nil { return "目录变动时" }
        if persistent { return config["KeepAlive"] is Bool ? "保持运行" : "按条件重启" }
        return login ? "加载时运行" : "按需唤醒"
    }

    private static func calendar(_ item: [String:Int]) -> String {
        let names = ["周日".tr,"周一".tr,"周二".tr,"周三".tr,"周四".tr,"周五".tr,"周六".tr,"周日".tr]
        let day = item["Weekday"].flatMap { names.indices.contains($0) ? names[$0] : nil }
        let date = [item["Month"].map { String(format:"%ld 月".tr,$0) }, item["Day"].map { String(format:"%ld 日".tr,$0) }, day].compactMap { $0 }.joined()
        let hour = item["Hour"].map { String(format:"%02d", $0) } ?? "*"
        let minute = item["Minute"].map { String(format:"%02d", $0) } ?? "*"
        return (date.isEmpty ? "" : date + " ") + hour + ":" + minute
    }
}

import CryptoKit
extension Job {
    static func signature(_ program: String, _ arguments: [String], _ directory: String) -> Data {
        var digest = SHA256()
        for value in [program, directory] + arguments {
            digest.update(data: Data(value.utf8))
            digest.update(data: Data([0]))
        }
        return Data(digest.finalize())
    }

    // 对比完整配置，避免保留环境变量及凭据。
    private static func digest(_ config: [String:Any]) throws -> Data {
        let xml = try PropertyListSerialization.data(fromPropertyList: config, format: .xml, options: 0)
        return Data(SHA256.hash(data: xml))
    }
    static func read(_ file: String) throws -> Job {
        let data = try Data(contentsOf: URL(fileURLWithPath: file))
        guard let map = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String:Any] else {
            throw DeskError("无法识别服务配置")
        }
        return try Job(config: map, file: file)
    }
}
