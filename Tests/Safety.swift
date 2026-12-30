import Foundation

extension Discovery {
    static func safety() throws {
        let fake = ["python3", "serve.py", "--name",Profile.studioModule,"--studio",
                    FileManager.default.temporaryDirectory.path+"/" + Profile.roomPrefix + "sample"]
        let imposter = Extras.classify(fake, cwd:"/work" + Profile.studioPath, binary:"python3")
        let version = "homebrew.mxcl.postgresql@16"
        let args = [".venv/bin/python","-B","-m",Profile.studioModule,"--port","0","--studio",fake.last!]
        let root = ProcessRow("1990345 1 \(getuid()) 0 1 00:02 .venv/bin/python"[...], sockets:[:])!
        let child = ProcessRow("1990346 1990345 \(getuid()) 0 1 00:01 task"[...], sockets:[:])!
        let group = ProcessTable(items:[1990345:root, 1990346:child], networkAvailable:true)
        let parent = Extras.listener(root, table: group)
        expect(parent.members.count == 2 && !parent.reclaimable, "监听实例包含子进程且不可直接清理")
        expect(Extras.classify(args, cwd:"/work" + Profile.studioPath,binary:"python")?.1 == true, "识别精确的测试工作室入口")
        let state = Registration(loaded:true, runs:"3", pending:true)
        let job = try Job(config:["Program":"python3","Label":"local.test","StartInterval":90], file:"test")
        let scheduled = Service(id:"test", kind:.personal, guide:job.info, members:[], job:job,
                                registration:state, disabled:true)
        let checks = [(imposter?.1 != true, "其他 Python 入口不能被当作测试工作室"),
                      (Job.valid(version), "接受 Homebrew 版本化服务标识"),
                      (scheduled.status == "等待调度", "禁用自启不掩盖当前注册任务状态")]
        for (ok, name) in checks where !ok { print("未通过 ·",name) }
        for (ok, name) in checks { expect(ok,name) }
    }
}
