import Foundation

extension Discovery {
    private static func launchFiles(in folder: URL) throws -> [URL] {
        guard FileManager.default.fileExists(atPath:folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)
    }

    static func inventory() throws {
        let table = try ProcessTable.capture()
        let own = table.items[getpid()]
        expect(own?.user == getuid() && own?.birth != nil, "按本机 UID 及进程出生时间定位实例")
        let services = try Inventory.scan()
        filters(services)
        expect(Set(services.map(\.id)).count == services.count, "同名服务不会合并或覆盖")
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents")
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let empty = try launchFiles(in:missing)
        expect(empty.isEmpty, "尚未创建用户启动项目录时按空列表检查")
        let files = try launchFiles(in:home)
        let configs = files.filter { file in
            guard file.pathExtension == "plist", let data = try? Data(contentsOf:file),
                  let obj = try? PropertyListSerialization.propertyList(from:data, format:nil) as? [String:Any]
            else { return false }
            return obj["Label"] != nil && (obj["Program"] != nil || obj["ProgramArguments"] != nil)
        }
        expect(Set(configs.map(\.path)).isSubset(of: Set(services.compactMap { $0.job?.file })), "覆盖全部可读用户启动项")
        let tmp = FileManager.default.temporaryDirectory.path
        let path = (tmp.hasPrefix("/private/") ? tmp : "/private"+tmp) + "/" + Profile.testPrefix + "xyz"
        let match = Extras.classify(["/work" + Profile.sitePath + "/.venv/bin/python","-W","ignore","-B","srv.py","repo","8851","solo"], cwd:path, binary:"python")
        expect(match?.1 == true, "匹配 macOS 临时目录对应的真实路径")
        expect(Extras.classify(["python","srv.py"], cwd:"/tmp/other", binary:"python") == nil, "不把同名脚本误判成测试进程")
        print("总数", services.count)
    }
}
