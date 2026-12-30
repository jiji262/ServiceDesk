import Foundation

extension Discovery {
    // 只注册测试专用、自动到期的 sleep，退出时卸载，不修改持久禁用表。
    static func lifecycle() throws {
        let dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build")
        let label = "local.servicedesk.smoke." + UUID().uuidString.lowercased()
        let url = dir.appendingPathComponent(label + ".plist")
        let map: [String: Any] = ["Label":label, "ProgramArguments":["/bin/sleep","45"], "RunAtLoad":true]
        let plist = try PropertyListSerialization.data(fromPropertyList:map, format:.xml, options:0)
        try plist.write(to:url, options:.withoutOverwriting)
        defer { try? FileManager.default.removeItem(at:url) }
        let job = try Job.read(url.path)
        guard Registration.inspect(job.target).loaded == false else { throw DeskError("测试名称冲突") }
        let ctrl = Controller(directory:dir.path)
        var row = Service(id:label, kind:.personal, guide:job.info, members:[], job:job,
                          registration:Registration(loaded:false), disabled:false)
        defer {
            if Registration.inspect(job.target).path == url.path { _ = Local.ctl(["bootout",job.target]) }
        }
        _ = try ctrl.apply(.start, to: row)
        Thread.sleep(forTimeInterval:0.25)
        var running = Registration.inspect(job.target)
        for _ in 0..<15 where running.pid == nil {
            Thread.sleep(forTimeInterval:0.15)
            running = Registration.inspect(job.target)
        }
        if running.pid == nil {
            let details = Local.ctl(["print",job.target]).text.split(separator:"\n")
            for line in details where ["state =","program =","path =","runs =","exit","spawn","reason","pended"].contains(where: { line.contains($0) }) {
                print(line)
            }
        }
        guard running.pid != nil, running.path == url.path else { throw DeskError("临时任务未按预期运行") }
        print("通过 · 独立临时服务真实启动，PID", running.pid ?? -1)
        row.registration = running
        var stale = row
        stale.registration.pid = -1
        do {
            _ = try ctrl.apply(.stop, to: stale)
            throw DeskError("错误操作了过期实例")
        } catch let error as DeskError where error.localizedDescription.contains("目标实例已变化") {
            print("通过 · PID 变化后取消停止请求")
        }
        _ = try ctrl.sequence([.stop,.start],row:row)
        for _ in 0..<20 {
            row.registration = Registration.inspect(job.target)
            if row.pid != nil { break }
            Thread.sleep(forTimeInterval:0.15)
        }
        guard row.pid != nil, row.pid != running.pid else { throw DeskError("重启未产生新实例") }
        print("通过 · 组合操作已重新注册隔离实例")
        _ = try ctrl.apply(.stop, to: row)
        guard Registration.inspect(job.target).loaded == false else { throw DeskError("测试服务尚未卸载") }
        print("通过 · 仅停止指定临时服务，已读回未加载")
    }
}
