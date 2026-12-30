import Foundation

func expect(_ condition: Bool, _ message: String) {
    guard condition else {
        FileHandle.standardError.write(Data("失败 · \(message)\n".utf8))
        exit(1)
    }
    print("通过 · \(message)")
}

@main
enum Discovery {
    @MainActor static func main() {
        do { try check() } catch {
            print("失败 ·",error.localizedDescription)
            exit(1)
        }
    }

    @MainActor static func check() throws {
        try storeTests()
        if CommandLine.arguments.contains("--only-smoke") { try lifecycle(); return }
        try monitorTests()
        try residueTests()
        try managedTests()
        if CommandLine.arguments.contains("--only-residue") { return }
        runtime()
        try safety()
        try loadedJob()
        candidates()
        try controls()
        if CommandLine.arguments.contains("--lifecycle") { try lifecycle() }
        try listener()
        try inventory()
        let config: [String: Any] = [
            "Label": "com.google.example.update",
            "ProgramArguments": ["/opt/homebrew/bin/node", "/home/example/service.mjs", "--token", "should-not-print"],
            "EnvironmentVariables": ["SECRET": "private"],
            "KeepAlive": true
        ]
        let job = try Job(config: config, file: "/tmp/x.plist")
        expect(job.info.name == "Google 更新助手" && job.binary == "node", "按服务标识识别 node")
        expect(job.script == "/home/example/service.mjs" && job.schedule == "保持运行", "只提取入口路径及触发方式")
        expect(!String(describing: job).contains("should-not-print"), "不保存命令行秘密")
        let unknown = try Job(config: ["Label":"local.foo", "ProgramArguments":["python3", "-B", "/tmp/a b/tool.py"],
                                      "StartInterval":120], file: "/tmp/foo.plist")
        expect(unknown.info.name.contains("tool.py") && unknown.schedule == "每 2 分钟", "识别新脚本和间隔")
        let weekly = try Job(config: ["Label":"local.example.weekly", "Program":"/bin/true",
                                    "StartCalendarInterval":["Weekday":1,"Hour":3,"Minute":17]], file:"/tmp/a.plist")
        expect(weekly.schedule == "周一 03:17", "按日历显示实际触发时间")
        let hidden = try Job(config: ["Label":"local.example.background", "Program":"/bin/true",
                                    "LimitLoadToSessionType":"Background"], file:"/tmp/b.plist")
        expect(hidden.domain == "user/\(getuid())", "无图形界面的用户任务使用 user 域")
        expect((try? Job(config: ["Label":"bad/path", "Program":"/bin/true"], file:"x")) == nil, "拒绝含斜杠的服务名")
    }
}
