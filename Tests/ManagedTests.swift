import Foundation

extension Discovery {
    static func managedTests() throws {
        let json = """
        [{"id":"0123456789abcdef","pid":230,"check_pid":456,"project":"/tmp/项目 A","command":"node",
          "started":"2026-12-30T12:00:00+08:00","remaining":301,"ports":[5123,6150]}]
        """
        let runs = try ManagedRun.decode(json)
        let first = runs[0]
        let grouped = json.replacingOccurrences(of:"\"ports\":",with:"\"service_ports\":[5123],\"check_ports\":[6150],\"ports\":")
        let split = try ManagedRun.decode(grouped)[0]
        expect(split.servicePorts == [5123] && split.checkPorts == [6150] && !split.sameTask(as:first), "托管端口归属变化要求重新确认")
        let badPorts = grouped.replacingOccurrences(of:"[6150]",with:"[1234]")
        expect((try? ManagedRun.decode(badPorts)) == nil, "拒绝端口分组与总表不符")
        let now = Date()
        expect(first.secondsLeft(at:now.addingTimeInterval(400),updated:now) == 0, "过期剩余时间归零")
        expect(first.checkPID == 456 && first.ports == [5123,6150], "保留服务与测试端口及辅助进程")
        expect(first.project == "/tmp/项目 A" && first.remaining == 301, "解析中文项目和剩余期限")
        for bad in ["../run", "230", "0123456789abcdef\n"] {
            let data = json.replacingOccurrences(of:first.id,with:bad)
            expect((try? ManagedRun.decode(data)) == nil, "拒绝非登记 ID")
        }
        let list = String(json.dropFirst().dropLast())
        expect((try? ManagedRun.decode("[\(list),\(list)]")) == nil, "拒绝重复托管 ID")
        let changed = try ManagedRun.decode(json.replacingOccurrences(of:"230,",with:"880,"))[0]
        expect(!first.sameTask(as: changed), "ID 相同但 PID 改变时禁止操作")
        let stale = try ManagedRun.decode(json.replacingOccurrences(of:"6150",with:"9000"))[0]
        expect(!first.sameTask(as: stale), "监听端口更换时要求重新确认")
        let later = try ManagedRun.decode(json.replacingOccurrences(of:"301,",with:"240,"))[0]
        expect(first.sameTask(as:later), "自然倒计时不改变服务归属")
        var item = fixtureRow()
        item.managed = first
        item.temporary = true
        expect(!Scope.residue.includes(item) && Scope.managed.includes(item), "正常托管任务与疑似残留分开")
        expect(!item.reclaimable && item.operations == [.extendRun,.finishRun], "托管任务仅能经运行 ID 管理")
        expect(item.matches(first.id), "可以搜索托管 ID")
        expect(Scope.managed.actions(for:item) == [.extendRun,.finishRun], "托管视图按登记 ID 操作")
        var exposed = fixtureRow(tcp:TCP(ports:[5123],external:true))
        exposed.managed = first
        exposed.observe(previous:nil,at:Date())
        expect(exposed.quietSeconds == nil, "托管任务对外监听时不计空闲")
        try liveRegistry()
    }

    private static func liveRegistry() throws {
        let runs = try Launcher.list()
        guard let mine = runs.first(where:{ $0.pid == getpgrp() || $0.checkPID == getpgrp() }) else {
            expect(ProcessInfo.processInfo.environment["DESK_REQUIRE_RUN"] == nil, "本次测试已登记")
            return
        }
        let member = fixtureRow().members[0]
        expect(!Launcher.unmanaged(member, among:runs), "同组子进程禁止走原手动停止入口")
        expect(Launcher.unmanaged(member, among:[]), "可区分未托管的进程组")
        let snapshot = try Inventory.snapshot()
        let rows = snapshot.rows.filter { $0.managed?.id == mine.id }
        expect(rows.count == 1 && rows[0].members.contains { $0.pid == getpid() }, "识别真实启动器及本次测试所在进程组")
        expect(snapshot.rows.filter { $0.kind == .developer && $0.pid == mine.pid }.count == 1, "托管实例仅展示一次")
        let paused = InventorySnapshot(rows:[fixtureRow()], warning:"登记异常")
        let observed = paused.observing([], at:Date())
        expect(!observed[0].monitored && observed[0].observation == nil, "读取失败时暂停判定和计时")
    }
}
