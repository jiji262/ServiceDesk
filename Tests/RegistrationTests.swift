import Foundation

extension Discovery {
    static func loadedJob() throws {
        let path = "/tmp/local.test.plist"
        let sample = """
        gui/501/local.test = {
        \tpath = /tmp/local.test.plist
        \tstate = not running
        \tprogram = /bin/node
        \targuments = {
        \t\t/bin/node
        \t\t/my project/main.js
        \t}
        \tworking directory = /my project
        \truns = 4
        }
        """
        let job = try Job(config:["Label":"local.test","ProgramArguments":["/bin/node","/my project/main.js"],
                                  "WorkingDirectory":"/my project"], file:path)
        func changed(_ from: String, _ to: String) -> Registration {
            Registration.parse(ResultText(code:0,text:sample.replacingOccurrences(of:from,with:to)))
        }
        let live = Registration.parse(ResultText(code:0,text:sample))
        expect(live.unchanged(since:live, job:job), "同一服务支持带空格的路径")
        expect(!changed("main.js","old.js").matches(job), "同名注册项的实际脚本已变化时只读")
        expect(!changed("program = /bin/node","program = /bin/sh").matches(job), "检查实际解释器")
        expect(!changed("directory = /my","directory = /old").matches(job), "检查实际工作目录")
        expect(!changed("runs = 4","runs = 5").unchanged(since:live,job:job), "等待确认时任务已执行，禁止重复触发")
        let partial = changed("runs = 4","")
        expect(!partial.unchanged(since:partial,job:job), "无法确认运行次数时拒绝操作")
    }
}
