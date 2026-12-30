import Foundation

struct IntegrationReport {
    struct Item: Identifiable {
        let id: String
        let detail: String
        let ports: Set<Int>
    }
    var items = [Item]()
    var error: String?

    static func read(docker: Bool) -> Self {
        let tools = docker ? ["/usr/local/bin/docker","/opt/homebrew/bin/docker"] : ["/opt/homebrew/bin/brew","/usr/local/bin/brew"]
        guard let executable = tools.first(where: FileManager.default.isExecutableFile) else { return Self(error:"未找到命令行工具".tr) }
        let arguments = docker ? ["--host","unix://" + dockerSocket,"ps","--format","{{.ID}}\t{{.Names}}\t{{.Status}}\t{{.Ports}}"] : ["services","list","--json"]
        let output = Local.run(executable,arguments,timeout:12)
        guard output.ok else { return Self(error:"查询失败，请检查安装和运行状态".tr) }
        return parse(output.text,docker:docker)
    }

    private static var dockerSocket: String {
        let desktop = NSHomeDirectory() + "/.docker/run/docker.sock"
        return FileManager.default.fileExists(atPath:desktop) ? desktop : "/var/run/docker.sock"
    }

    static func parse(_ text: String, docker: Bool) -> Self {
        if !docker {
            struct Formula: Decodable { let name: String; let status: String }
            guard let list = try? JSONDecoder().decode([Formula].self,from:Data(text.utf8)) else { return Self(error:"无法解析结果".tr) }
            return Self(items:list.map { Item(id:$0.name,detail:$0.status,ports:[]) })
        }
        var items = [Item]()
        for line in text.split(separator:"\n") {
            let columns = line.components(separatedBy:"\t")
            guard columns.count == 4 else { return Self(error:"无法解析结果".tr) }
            let ports = columns[3].split(separator:",").compactMap { mapping -> Int? in
                let parts = mapping.components(separatedBy:"->")
                guard parts.count == 2, parts[1].hasSuffix("/tcp"), let port = parts[0].split(separator:":").last else { return nil }
                return Int(port)
            }
            items.append(Item(id:columns[1],detail:columns[2]+"  "+columns[3],ports:Set(ports)))
        }
        return Self(items:items)
    }
}

struct LogTail {
    static func read(_ path: String) throws -> String {
        let fd = open(path,O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw DeskError("日志不可读或不存在".tr) }
        let file = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd,&info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid() else { throw DeskError("仅查看本人拥有的普通日志文件".tr) }
        let start = max(0,info.st_size - 65536)
        try file.seek(toOffset:UInt64(start))
        let data = try file.read(upToCount:65536) ?? Data()
        guard !data.contains(0) else { throw DeskError("仅支持文本日志".tr) }
        let text = String(decoding:data,as:UTF8.self)
        if text.localizedCaseInsensitiveContains("PRIVATE KEY-----") { return "[已遮蔽]".tr }
        var lines = text.components(separatedBy:"\n").dropFirst(start == 0 ? 0 : 1)
        if lines.last == "" { lines = lines.dropLast() }
        return lines.suffix(300).map { line in
            let pattern = #"(?i)(authorization|password|passwd|secret|api[_-]?key|token|bearer|cookie|private key|://[^ /]+:[^ /]+@|^[A-Za-z0-9+/]{48,}={0,2}$)"#
            return line.range(of:pattern,options:.regularExpression) == nil ? line : "[已遮蔽]".tr
        }.joined(separator:"\n")
    }
}
