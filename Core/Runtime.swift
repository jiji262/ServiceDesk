import Foundation

struct ResultText {
    let code: Int32
    let text: String
    var ok: Bool { code == 0 }
}

enum Local {
    static let timeout: TimeInterval = 6

    static func run(_ tool: String, _ args: [String], timeout: TimeInterval = Local.timeout) -> ResultText {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: tool)
        task.arguments = args
        task.environment = ["LC_ALL":"C", "PATH":"/usr/bin:/bin:/usr/sbin:/sbin", "HOME":NSHomeDirectory(),"HOMEBREW_NO_AUTO_UPDATE":"1","HOMEBREW_NO_ANALYTICS":"1"]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        task.standardInput = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        task.terminationHandler = { _ in finished.signal() }
        do { try task.run() } catch { return ResultText(code: -1, text: "") }
        let deadline = DispatchWorkItem {
            if task.isRunning { task.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: deadline)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        finished.wait()
        deadline.cancel()
        return ResultText(code: task.terminationStatus, text: String(decoding: data, as: UTF8.self))
    }

    static func ctl(_ args: [String]) -> ResultText { run("/bin/launchctl", args) }
}

struct Registration: Equatable {
    var loaded: Bool?
    var pid: Int32?
    var path: String?
    var runs: String?
    var exit: String?
    var pending = false
    var invocation: Data?

    static func parse(_ output: ResultText) -> Self {
        if output.code == 113 { return Self(loaded: false) }
        guard output.ok else { return Self() }
        var fields = [String:String]()
        for line in output.text.split(separator: "\n") where line.hasPrefix("\t") && !line.hasPrefix("\t\t") {
            guard let split = line.range(of: " = ") else { continue }
            fields[String(line[line.startIndex..<split.lowerBound].dropFirst())] = String(line[split.upperBound...])
        }
        guard let state = fields["state"], let path = fields["path"] else { return Self() }
        let pid = fields["pid"].flatMap(Int32.init)
        if state == "running" && pid == nil { return Self() }
        return Self(loaded: true, pid: pid, path: path, runs: fields["runs"],
                    exit: fields["last exit code"] ?? fields["last terminating signal"],
                    pending: fields["pended nondemand spawn"] != nil,
                    invocation: signature(output.text, fields))
    }

    private static func signature(_ dump: String, _ fields: [String:String]) -> Data? {
        guard let program = fields["program"] else { return nil }
        var args = [program]
        if fields["arguments"] != nil {
            guard let start = dump.range(of:"\n\targuments = {\n"),
                  let end = dump[start.upperBound...].range(of:"\n\t}") else { return nil }
            let lines = dump[start.upperBound..<end.lowerBound].split(separator:"\n", omittingEmptySubsequences:false)
            guard lines.allSatisfy({ $0.hasPrefix("\t\t") }) else { return nil }
            args = lines.map { String($0.dropFirst(2)) }
        }
        return Job.signature(program, args, fields["working directory"] ?? "")
    }

    func matches(_ job: Job) -> Bool {
        loaded == false || (loaded == true && path == job.file && invocation == job.invocation)
    }

    func unchanged(since snapshot: Self, job: Job) -> Bool {
        guard loaded == snapshot.loaded, pid == snapshot.pid, matches(job) else { return false }
        return loaded == false || (runs.flatMap(UInt64.init) != nil && runs == snapshot.runs && snapshot.matches(job))
    }

    static func inspect(_ target: String) -> Self { parse(Local.ctl(["print", target])) }

    static func overrides(_ domain: String) -> [String: Bool]? {
        let output = Local.ctl(["print-disabled", domain])
        guard output.ok, output.text.contains("disabled services = {") else { return nil }
        var values = [String:Bool]()
        for row in output.text.split(separator: "\n") where row.contains("=>") {
            let parts = row.split(separator: "\"")
            guard parts.count >= 3 else { return nil }
            let key = String(parts[1])
            if row.hasSuffix("=> disabled") { values[key] = true }
            else if row.hasSuffix("=> enabled") { values[key] = false }
            else { return nil }
        }
        return values
    }
}

struct TCP {
    var ports = Set<Int>()
    var active = 0
    var external = false
    var addresses = Set<String>()

    static func parse(_ dump: String) -> [Int32: TCP] {
        var sockets = [Int32:TCP]()
        var pid: Int32?
        var address = ""
        for line in dump.split(separator: "\n") {
            switch line.first {
            case "p": pid = Int32(line.dropFirst())
            case "f": address = ""
            case "n": address = String(line.dropFirst())
            case "T":
                guard let pid else { continue }
                if line == "TST=LISTEN" { sockets[pid, default: TCP()].listen(address) }
                if line == "TST=ESTABLISHED" { sockets[pid, default: TCP()].active += 1 }
            default: break
            }
        }
        return sockets
    }

    private mutating func listen(_ address: String) {
        guard let port = Int(address.split(separator: ":").last ?? "") else { return }
        addresses.insert(address)
        ports.insert(port)
        if !address.hasPrefix("127.") && !address.hasPrefix("[::1]:") { external = true }
    }
}
