import Foundation

extension Discovery {
    @MainActor static func storeTests() throws {
        let suite = "local.servicedesk.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let file = "/tmp/local.fixture.plist"
        defaults.set([file:"Original"],forKey:"displayNames")
        let model = Store(defaults:defaults)
        let row = fixtureRow(tcp:TCP(ports:[15173,80],addresses:["127.0.0.1:15173","192.0.2.1:80"]))
        let job = try Job(config:["Label":"local.fixture","Program":"/bin/true"],file:file)
        let agent = Service(id:file,kind:.personal,guide:job.info,members:[],job:job)
        let now = Date()
        model.accept(InventorySnapshot(rows:[agent,row],warning:nil),at:now)
        expect(model.mode == .front && !model.notify && !model.menubar && !model.dockerEnabled && !model.brewEnabled,"默认仅前台且不启用外部集成或通知")
        expect(model.rule(agent).name == "Original" && model.history.isEmpty,"迁移旧别名、首扫不重复通知")
        model.choose(.all)
        model.query = "port:15173"
        model.choose(.ports)
        let listeners = Listener.all(model.filtered,query:model.search)
        expect(model.query == "port:15173" && listeners.count == 1 && listeners.first?.port == 15173,"切组保留搜索并展开精确端口")
        expect(row.localHTTP(80) == nil && row.localHTTP(15173)?.host == "127.0.0.1","网页入口只允许本机地址")
        expect(model.listener?.port == 15173 && model.listener?.url?.host == "127.0.0.1","选中地址与快捷操作一致")
        model.query = "pid:1"
        expect(model.current == nil && model.listener == nil,"空端口结果不得保留旧操作目标")
        model.query = "port:15173"
        model.star(row)
        model.choose(.favorites)
        model.accept(InventorySnapshot(rows:[row,agent],warning:nil,skipped:["/tmp/bad.plist"]),at:now.addingTimeInterval(15))
        expect(model.current?.id == row.id && model.history.count == 1,"刷新保留选中项并记录新增启动项")
        model.reveal(agent)
        expect(model.current?.id == file && model.query.isEmpty,"详情跳转清空过滤条件")
        model.accept(InventorySnapshot(rows:[row],warning:"offline"),at:now.addingTimeInterval(30))
        expect(model.current?.id == row.id && model.current?.observation == nil,"实例消失后恢复选择、检查不可用时暂停计时")
        expect(model.unavailable(.residue) && !model.unavailable(.ports),"托管工具不可用不影响 TCP 端口统计")
        let restored = Store(defaults:defaults)
        expect(restored.rule(row).favorite && restored.rule(agent).name == "Original","注解与迁移结果重启后仍有效")
    }
}
