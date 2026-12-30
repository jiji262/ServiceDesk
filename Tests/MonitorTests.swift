import Foundation

extension Discovery {
    static func monitorTests() throws {
        var row = fixtureRow(cpu:90,tcp:TCP(ports:[15173],addresses:["127.0.0.1:15173"]))
        let key = row.annotationKey
        row.annotate(Annotation(name:"Preview",purpose:"docs",project:"Demo",favorite:true,important:true))
        expect(row.matches("15173") && !row.matches("port:5173") && row.matches("port:15173"),"端口精确匹配")
        expect(row.matches("pid:\(getpid())") && row.matches("project:demo") && row.matches("status:running"),"PID、项目与状态查询")
        expect(row.matches("docs") && row.matches("preview") && Scope.favorites.includes(row),"本地说明与收藏可搜索")
        expect(row.annotationKey == key && row.operations.isEmpty && !Scope.review.includes(row),"设置不改变身份、不扩权")
        var exact = fixtureRow()
        exact.temporary = true
        exact.important = true
        expect(!Scope.review.includes(exact) && exact.operations.isEmpty,"重要测试服务不能直接清理")
        let job = try Job(config:["Label":"local.fixture","Program":"/bin/true","RunAtLoad":true,"StandardErrorPath":"/tmp/log"],file:"/tmp/local.fixture.plist")
        var agent = Service(id:job.file,kind:.personal,guide:job.info,members:[],job:job,registration:Registration(loaded:true,pid:12,runs:"1",exit:"1"),disabled:false)
        agent.diagnose()
        expect(agent.matches("status:error") && job.logs == ["/tmp/log"],"退出异常与日志路径")
        expect(agent.sequences == [[.stop,.start],[.stop,.disable]] && Scope.brew.actions(for:agent).isEmpty,"白名单组合与外部视图只读")
        expect((try? Controller().sequence([.start,.stop],row:agent)) == nil,"拒绝无效组合")
        agent.disabled = true
        expect(agent.stateLabel.contains("自启已禁用") && agent.running,"运行状态与禁用策略并存")
        agent.registration = Registration(loaded:false)
        expect(agent.sequences == [[.enable,.start]],"恢复许可与启动组合")
        agent.important = true
        expect(agent.sequences.isEmpty,"重要服务禁止组合操作")
        var timeline = Timeline()
        let now = Date()
        for i in 0...4 { timeline.record(&row,at:now.addingTimeInterval(Double(i * 15)),limits:Preferences()) }
        expect(row.alerts.contains("持续高占用"),"持续一分钟才提示高占用")
        row.alerts = []
        row.networkKnown = false
        timeline.record(&row,at:now.addingTimeInterval(100),limits:Preferences())
        expect(timeline.samples.last?.segment != timeline.samples.first?.segment && row.alerts.isEmpty && timeline.samples.last?.connections == nil,"断档分段且缺失连接不能算零")
        row.networkKnown = true
        timeline.record(&row,at:now.addingTimeInterval(115),limits:Preferences())
        expect(timeline.samples.last?.segment != timeline.samples.dropLast().last?.segment,"TCP 采样恢复后不跨缺口连线")
        timeline.record(&row,at:now.addingTimeInterval(86516),limits:Preferences())
        expect(timeline.samples.count == 1,"清理过期资源历史")
        var settings = Preferences(rules:[key:Annotation(httpPorts:[5173])])
        let restored = try Preferences.decode(JSONEncoder().encode(settings))
        expect(restored.rules == settings.rules,"本机配置往返")
        settings.rules[key]?.httpPorts = [0]
        expect((try? Preferences.decode(JSONEncoder().encode(settings))) == nil,"拒绝无效端口")
        let brew = IntegrationReport.parse(#"[{"name":"demo","status":"started"}]"#,docker:false)
        let docker = IntegrationReport.parse("abc\tdemo\tUp\t127.0.0.1:8000->80/tcp, 443/tcp, 0.0.0.0:9999->53/udp",docker:true)
        expect(brew.items.first?.id == "demo" && docker.items.first?.ports == [8000],"容器仅关联发布的主机 TCP 端口")
        expect(IntegrationReport.parse("broken",docker:true).error != nil,"报告外部工具解析错误")
        try logTests()
    }

    private static func logTests() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:dir) }
        let file = dir.appendingPathComponent("sample.log")
        try Data("ok\npassword=example\napi-key=example\n".utf8).write(to:file)
        let output = try LogTail.read(file.path)
        expect(output.hasPrefix("ok") && !output.contains("example"),"日志常见敏感行遮蔽")
        try Data("-----BEGIN PRIVATE KEY-----\nexample\n-----END PRIVATE KEY-----".utf8).write(to:file)
        let block = try LogTail.read(file.path)
        expect(!block.contains("example"),"多行敏感块不显示")
        let link = dir.appendingPathComponent("link")
        try fm.createSymbolicLink(at:link,withDestinationURL:file)
        expect((try? LogTail.read(link.path)) == nil,"拒绝符号链接日志")
    }
}
