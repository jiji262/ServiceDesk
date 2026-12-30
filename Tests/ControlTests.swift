import Foundation

extension Discovery {
    static func controls() throws {
        let label = "local.servicedesk.example"
        let file = Inventory.personal + "/" + label + ".plist"
        let job = try Job(config: ["Label": label, "Program":"/bin/sleep", "KeepAlive":true], file:file)
        var row = Service(id:file, kind:.personal, guide:job.info, members:[], job: job,
                          registration:Registration(loaded:true, pid:123, path:file), disabled:false)
        expect(row.operations == [.stop, .disable], "保持运行的服务支持独立停止和禁用")
        expect(Operation.stop.command(for: job, loaded: true) == ["bootout", job.target], "仅停止指定的服务标识")
        expect(Operation.disable.command(for:job, loaded:true) == ["disable", job.target], "禁用不结束当前实例")
        row.disabled = true
        expect(row.operations == [.stop, .enable], "已禁用但还在运行的实例仍可停止")
        row.registration = Registration(loaded:false)
        expect(row.operations == [.enable], "禁用后不能隐式重新启用")
        row.disabled = false
        expect(row.operations == [.start, .disable], "未加载可按启动文件恢复")
        expect(Operation.start.command(for:job, loaded:false) == ["bootstrap", job.domain, file], "只加载单个配置")
        row.conflict = true
        expect(row.operations.isEmpty, "冲突标签不开放操作")
        row.conflict = false
        row.registration = Registration()
        expect(row.operations.isEmpty, "未知状态不可操作")
        let system = try Job(config: ["Label":"com.apple.demo","Program":"/bin/true"], file:file)
        row.job = system
        row.registration = Registration(loaded:false)
        expect(row.operations.isEmpty, "禁止管理 Apple 组件")
    }
}
