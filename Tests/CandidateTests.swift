import Foundation

extension Discovery {
    static func candidates() {
        let account = getuid()
        let ports = [Int32(1990435):TCP(ports:[4080],active:1),Int32(1990436):TCP(ports:[4081])]
        let root = ProcessRow("1990435 1 \(account) 0 1 00:02 /demo/test"[...], sockets:ports)!
        let child = ProcessRow("1990436 1990435 \(account) 0 1 00:01 /demo/child"[...], sockets:ports)!
        let info = Guide(name:"test",purpose:"",impact:"",optional:true)
        var row = Service(id:"demo",kind:.developer,guide:info,members:[root,child])
        expect(!Scope.review.includes(row), "活跃连接排除清理候选")
        expect(row.ports == [4080], "独立监听进程不冒领子服务的端口")
        row = Service(id:"other",kind:.application,guide:info,members:[child],networkKnown:false)
        expect(!Scope.review.includes(row), "连接状态未知时不建议清理")
        row.networkKnown = true
        expect(Scope.review.includes(row) && row.operations.isEmpty, "可选应用只列建议，不提供直接停止")
    }
}
