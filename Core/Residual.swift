import Foundation

struct IdleObservation {
    static let threshold: TimeInterval = 5 * 60
    static let refresh: TimeInterval = 15
    static let maxGap = refresh * 2
    static let cpuLimit = 1.0
    let first: Date
    let latest: Date
    var duration: TimeInterval { latest.timeIntervalSince(first) }
}

extension Service {
    var quietSeconds: TimeInterval? { observation?.duration }

    var quietNow: Bool {
        networkKnown && !external && active == 0 && !members.isEmpty && cpu < IdleObservation.cpuLimit
    }

    var monitored: Bool {
        guard inspectionAvailable, kind == .developer, managed == nil, job == nil, !conflict, !guide.protected, quietNow else { return false }
        guard !ports.isEmpty, members.count == 1, let p = members.first else { return false }
        guard p.parent == 1, p.user == getuid(), p.birth != nil, p.started != nil else { return false }
        return temporary || temporaryRuntime
    }

    var suspect: Bool {
        monitored && (temporary || (quietSeconds ?? 0) >= IdleObservation.threshold)
    }

    private static let tempRoots = ["/private/tmp", "/tmp", Extras.canonical(NSTemporaryDirectory())]

    private var temporaryRuntime: Bool {
        let interpreters = ["node", "deno", "bun", "ruby", "php"]
        let name = binary.lowercased()
        guard name.hasPrefix("python") || interpreters.contains(name) else { return false }
        return [folder,script].contains { value in
            guard value.hasPrefix("/") else { return false }
            let normalized = Extras.canonical(value)
            return Self.tempRoots.contains { normalized == $0 || normalized.hasPrefix($0 + "/") }
        }
    }

    mutating func observe(previous: Service?, at now: Date) {
        guard inspectionAvailable, kind == .developer, quietNow, members.first?.birth != nil,
              managed != nil || monitored else {
            observation = nil
            return
        }
        let start = previous.flatMap { continuity($0, at:now) } ?? now
        observation = IdleObservation(first:start,latest:now)
    }

    private func continuity(_ old: Service, at now: Date) -> Date? {
        guard old.id == id, let sample = old.observation, old.ports == ports,
              old.folder == folder, old.script == script else { return nil }
        let elapsed = now.timeIntervalSince(sample.latest)
        guard elapsed >= 0, elapsed <= IdleObservation.maxGap else { return nil }
        return sameProcesses(as:old) ? sample.first : nil
    }

    func sameProcesses(as old: Service) -> Bool {
        let oldMembers = Dictionary(grouping:old.members, by:\.pid)
        return old.members.count == members.count && members.allSatisfy { item in
            guard let before = oldMembers[item.pid]?.first else { return false }
            return item.birth != nil && before.birth == item.birth && before.parent == item.parent && before.path == item.path
        }
    }
}
