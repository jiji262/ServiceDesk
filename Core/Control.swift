import Foundation

enum Operation: String, Identifiable {
    case stop = "停止服务", start = "启动服务", load = "加载任务", run = "立即运行"
    case disable = "禁用自启", enable = "允许自启", terminate = "停止测试"
    case finishRun = "停止托管任务", extendRun = "延长 30 分钟"
    var id: String { rawValue }

    var detail: String {
        switch self {
        case .finishRun: return "通过登记 ID 停止这一组服务和测试，未保存的测试结果可能丢失。"
        case .extendRun: return "在当前剩余时间上增加 30 分钟。测试结束时仍会自动回收。"
        case .stop: return "从当前登录会话卸载，运行中的任务也会停止。自启设置保持原样。"
        case .disable: return "禁止以后自动加载。已加载的任务仍可能继续运行，如需立即停止请另选「停止服务」。"
        case .enable: return "恢复自动加载许可。尚未加载的服务可单独启动，系统后台权限仍可能限制运行。"
        case .terminate: return "只向这一测试进程发送正常退出请求。没有自动恢复入口。"
        case .run: return "现在触发一次任务，可能执行同步、发送通知或进行其他已配置的操作。"
        case .load: return "恢复任务注册，等待下一个触发条件。"
        case .start: return "按当前配置启动服务。带有加载即运行设置的任务会立即执行。"
        }
    }

    func command(for job: Job, loaded: Bool) -> [String] {
        switch self {
        case .stop: return ["bootout",job.target]
        case .disable: return ["disable",job.target]
        case .enable: return ["enable",job.target]
        case .load: return ["bootstrap",job.domain,job.file]
        case .start, .run: return loaded ? ["kickstart",job.target] : ["bootstrap",job.domain,job.file]
        case .terminate, .finishRun, .extendRun: return []
        }
    }
}

extension Service {
    var sequences: [[Operation]] {
        guard let job, !important, !(job.timed && job.loginStart) else { return [] }
        let resume: Operation = job.loginStart ? .start : .load
        if operations.contains(.stop), operations.contains(.disable) { return [[.stop,resume],[.stop,.disable]] }
        if operations.contains(.enable), registration.loaded == false { return [[.enable,resume]] }
        return []
    }

    var operations: [Operation] {
        if let managed {
            guard managed.remaining > 0 else { return [] }
            return networkKnown ? [.extendRun, .finishRun] : [.extendRun]
        }
        if kind == .developer { return reclaimable && !important ? [.terminate] : [] }
        guard kind == .personal, let job, !job.system, !job.label.hasPrefix("com.apple."),
              !conflict, let loaded = registration.loaded, let disabled else { return [] }
        var actions = [Operation]()
        if loaded { actions.append(.stop) }
        if !running && !disabled {
            if !loaded && !job.loginStart { actions.append(.load) }
            else { actions.append(job.timed || !job.loginStart ? .run : .start) }
        }
        actions.append(disabled ? .enable : .disable)
        return actions
    }
}

struct Controller {
    var directory = Inventory.personal

    func sequence(_ actions: [Operation], row: Service) throws -> String {
        guard row.sequences.contains(actions), let job = row.job else { throw DeskError("操作无效".tr) }
        let first = try apply(actions[0], to:row)
        do {
            var fresh = row
            fresh.registration = Registration.inspect(job.target)
            guard let policy = Registration.overrides(job.domain) else { throw DeskError("无法核对启动状态".tr) }
            fresh.disabled = policy[job.label] ?? job.disabled
            if actions[0] == .stop {
                guard fresh.registration.loaded == false, fresh.disabled == row.disabled else { throw DeskError("目标状态已变化".tr) }
            } else {
                guard fresh.disabled == false, fresh.registration.unchanged(since:row.registration,job:job) else { throw DeskError("目标状态已变化".tr) }
            }
            return first.tr + " " + (try apply(actions[1], to:fresh)).tr
        } catch {
            throw DeskError(first.tr + " · " + actions[1].rawValue.tr + ": " + error.localizedDescription.tr)
        }
    }

    func apply(_ action: Operation, to row: Service) throws -> String {
        guard row.operations.contains(action) else { throw DeskError("此项只读或状态已变化，请刷新。") }
        if row.managed != nil { return try Launcher.apply(action, to:row) }
        if action == .terminate { return try stopTest(row) }
        guard let job = row.job else { throw DeskError("未找到服务配置。") }
        try validate(job, row:row)
        let command = action.command(for: job, loaded: row.registration.loaded == true)
        let result = Local.ctl(command)
        guard result.ok else { throw DeskError(String(format:"launchctl 返回 %d。请检查后台权限和服务状态。".tr,result.code)) }
        if action == .start && row.registration.loaded == false {
            try startIfDeferred(job)
        }
        return try verify(action, job: job)
    }

    private func startIfDeferred(_ job: Job) throws {
        let state = Registration.inspect(job.target)
        guard state.loaded == true, state.matches(job), state.pid == nil, state.runs == "0", state.pending else { return }
        // 只补发显式启动，不替换活跃实例，也不对定时任务补跑。
        guard !job.timed, Local.ctl(["kickstart", job.target]).ok else {
            throw DeskError("配置已加载，系统尚未启动进程。")
        }
    }

    private func validate(_ job: Job, row: Service) throws {
        guard job.file == directory + "/" + job.label + ".plist",
              try Job.read(job.file) == job else { throw DeskError("配置已变化或路径不匹配，已取消。") }
        let attributes = try FileManager.default.attributesOfItem(atPath:job.file)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
              let bits = attributes[.posixPermissions] as? NSNumber, bits.intValue & 0o022 == 0
        else { throw DeskError("配置归属或写入权限不符合要求，请先检查文件。") }
        let sibling = job.domain.hasPrefix("gui/") ? "user/\(getuid())" : "gui/\(getuid())"
        let other = Registration.inspect(sibling + "/" + job.label)
        guard other.loaded == false, let policy = Registration.overrides(job.domain),
              (policy[job.label] ?? job.disabled) == row.disabled else {
            throw DeskError("其他会话有同名服务或自启设置变化，请刷新。")
        }
        let live = Registration.inspect(job.target)
        guard live.unchanged(since: row.registration, job:job) else {
            throw DeskError("目标实例已变化，请刷新后重新确认。")
        }
    }

    private func verify(_ action: Operation, job: Job) throws -> String {
        if action == .disable || action == .enable {
            guard let flags = Registration.overrides(job.domain),
                  (flags[job.label] ?? job.disabled) == (action == .disable) else {
                throw DeskError("自启设置尚未确认，请刷新后复查。")
            }
            return action == .disable ? "已禁用自启，当前加载状态单独管理。" : "已允许自启。"
        }
        let live = Registration.inspect(job.target)
        guard live.loaded == (action != .stop) else { throw DeskError("操作已发出，尚未确认注册状态。") }
        if action == .stop { return "已从当前会话卸载。" }
        guard live.matches(job) else { throw DeskError("未确认注册配置，请刷新。") }
        if live.pid != nil { return "服务正在运行。" }
        return action == .load ? "已加载，等待触发。" : "已提交启动请求，请查看运行状态和退出记录。"
    }

    private func stopTest(_ row: Service) throws -> String {
        let runs = try Launcher.list()
        let table = try ProcessTable.capture()
        guard let old = row.members.first, old.pid > 1, let pid = row.pid,
              let current = table.items[pid], current.birth == old.birth, current.path == old.path,
              current.group == old.group, Launcher.unmanaged(current, among:runs),
              current.cwd == row.directory, !current.sockets.ports.isEmpty,
              current.sockets.ports == old.sockets.ports,
              Extras.listener(current, table:table).reclaimable,
              table.family(pid).count == 1 else { throw DeskError("实例、托管归属、连接或子进程已变化，未停止。") }
        guard kill(pid, SIGTERM) == 0 else { throw DeskError("进程已退出或拒绝停止。") }
        for _ in 0..<12 {
            Thread.sleep(forTimeInterval:0.1)
            if kill(pid, 0) == -1 && errno == ESRCH { return "测试进程已退出。" }
        }
        return "已发送退出请求，进程尚未确认退出，未强制结束。"
    }
}
