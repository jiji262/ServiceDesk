import Foundation

extension Discovery {
    static func fixtureRow(parent: Int32 = 1, cpu: Double = 0, tcp: TCP = TCP(ports:[8811])) -> Service {
        let line = "\(getpid()) \(parent) \(getuid()) \(cpu) 2 10:00 /usr/bin/python3"
        let p = ProcessRow(line[...], sockets:[getpid():tcp])!
        let guide = Guide(name:"临时预览", purpose:"", impact:"")
        return Service(id:"fixture", kind:.developer, guide:guide, members:[p], directory:"/private/tmp/preview")
    }

    static func residueTests() throws {
        var exact = fixtureRow()
        exact.temporary = true
        expect(Scope.residue.includes(exact), "识别父进程已脱离的已知临时服务")
        expect(Scope.residue.actions(for:exact).isEmpty && Scope.review.actions(for:exact) == [.terminate],
               "疑似残留页只提醒，保留原清理候选的手动确认入口")
        var temp = fixtureRow()
        temp.directory = "/private" + Extras.canonical(NSTemporaryDirectory()) + "/test-helper"
        expect(Scope.observing.includes(temp), "兼容 macOS 临时目录的真实路径")
        expect(!Scope.residue.includes(fixtureRow()), "未知服务不能仅凭父进程为 1 认定残留")
        var normal = fixtureRow()
        normal.directory = "/work/normal"
        expect(!normal.monitored, "排除普通工作目录里的主服务")
        let child = Service(id:"family",kind:.developer,guide:exact.guide,members:exact.members + exact.members,
                            directory:exact.folder,temporary:true)
        expect(!child.monitored, "仍有子进程的服务不提示为残留")
        var unknown = exact
        unknown.networkKnown = false
        var system = exact
        system.conflict = true
        let excluded = [fixtureRow(parent:42), fixtureRow(cpu:2), unknown, system,
                        fixtureRow(tcp: TCP(ports:[8080], active:1)),
                        fixtureRow(tcp: TCP(ports:[8080], external:true))]
        expect(!excluded.contains(where:\.monitored), "排除父进程仍在、繁忙、未知、冲突、活跃连接与外部监听")
        for root in ["/tmp", "/private/tmp", NSTemporaryDirectory()] {
            temp.directory = root
            expect(temp.monitored, "从临时目录根路径启动的服务可以观察")
        }
        temp.directory = "/tmp-work/preview"
        expect(!temp.monitored, "目录名相似的普通项目不观察")
        try observeIdle()
    }

    private static func observeIdle() throws {
        var current = fixtureRow()
        let start = Date(timeIntervalSince1970:1000)
        func sample(_ n: Int) -> Date { start.addingTimeInterval(Double(n)*15) }
        current.observe(previous:nil, at:start)
        expect(current.quietSeconds == 0, "首次观察不得把进程年龄当空闲时间")
        for index in 1...20 {
            let previous = current
            current.observe(previous:previous, at:sample(index))
        }
        expect(current.quietSeconds == 300 && Scope.residue.includes(current), "未知临时监听连续低负载五分钟才进入待核对")
        expect(current.operations.isEmpty, "普通疑似残留只读")
        var publicRow = fixtureRow(tcp: TCP(ports:[8811],external:true))
        publicRow.observe(previous:current, at:sample(21))
        var nowLocal = fixtureRow()
        nowLocal.observe(previous:publicRow, at:sample(22))
        expect(publicRow.observation == nil && nowLocal.quietSeconds == 0, "外部监听的时间不能计入本机空闲")
        var active = fixtureRow(tcp: TCP(ports:[8811],active:1))
        active.observe(previous:current, at:sample(21))
        expect(active.quietSeconds == nil && !Scope.residue.includes(active), "出现连接即结束空闲观察")
        var changed = fixtureRow(tcp: TCP(ports:[8812]))
        changed.observe(previous:current, at:sample(21))
        expect(changed.quietSeconds == 0, "换端口后重置空闲时间")
        var late = current
        late.observe(previous:current, at:sample(30))
        expect(late.quietSeconds == 0 && !Scope.residue.includes(late), "暂停或休眠后的间隔不计空闲")
    }
}
