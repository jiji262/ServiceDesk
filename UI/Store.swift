import SwiftUI
import UserNotifications

enum Sampling: String, CaseIterable { case manual = "手动检查", front = "仅前台", background = "后台观察" }

struct Request: Identifiable {
    let row: Service
    let action: Operation
    var next: Operation?
    let id = UUID()
    var title: String { action.rawValue.tr + (next.map { " → " + $0.rawValue.tr } ?? "") }
}

extension Service {
    var combinations: [Request] {
        sequences.map { Request(row:self,action:$0[0],next:$0[1]) }
    }
}

@MainActor final class Store: ObservableObject {
    @Published private(set) var rows = [Service]()
    @Published private(set) var filtered = [Service]()
    @Published private(set) var scope: Scope = .overview
    @Published var query = "" { didSet { refilter() } }
    @Published var order = [KeyPathComparator<Service>]() { didSet { refilter() } }
    @Published var project = "" { didSet { refilter() } }
    @Published var selected: String?
    @Published var portOrder = [KeyPathComparator(\Listener.port)] { didSet { refilter() } }
    @Published var listenerID: String? { didSet { if scope == .ports { selected = listener?.row.id } } }
    private(set) var listeners = [Listener]()
    var listener: Listener? { listeners.first { $0.id == listenerID } }
    func unavailable(_ section: Scope) -> Bool {
        if updated == nil || error != nil { return true }
        if section == .ports { return rows.contains { !$0.networkKnown } }
        return section.isInspection && inspectionWarning != nil
    }
    @Published var updated: Date?
    @Published var reading = false
    @Published var applying = false
    @Published var request: Request?
    @Published var message: String?
    @Published var failed = false
    @Published var error: String?
    @Published var inspectionWarning: String?
    @Published var copied: String?
    @Published var rename: Service?
    @Published var inspector = true
    @Published var preferences: Preferences { didSet { persist(preferences,"preferences2"); decorate() } }
    @Published var history: [Activity] { didSet { persist(history,"events2") } }
    @Published var mode: Sampling { didSet { defaults.set(mode.rawValue,forKey:"sampling2") } }
    @Published var menubar: Bool { didSet { defaults.set(menubar,forKey:"menu2") } }
    @Published var notify: Bool { didSet { defaults.set(notify,forKey:"notify2") } }
    @Published var brewEnabled: Bool { didSet { defaults.set(brewEnabled,forKey:"brew2"); integrationsChanged() } }
    @Published var dockerEnabled: Bool { didSet { defaults.set(dockerEnabled,forKey:"docker2"); integrationsChanged() } }
    @Published var brew = IntegrationReport()
    @Published var docker = IntegrationReport()
    private(set) var timelines = [String:Timeline]()
    private(set) var skipped = [String]()
    private(set) var elapsed = 0.0
    private let defaults: UserDefaults
    private var timer: Task<Void,Never>?
    private var toast: Task<Void,Never>?
    private var needsRefresh = false
    private var lastIntegration = Date.distantPast
    private var known: Set<String>?
    private var failures = [String:String]()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        preferences = defaults.data(forKey:"preferences2").flatMap { try? Preferences.decode($0) } ?? Preferences()
        history = defaults.data(forKey:"events2").flatMap { try? JSONDecoder().decode([Activity].self,from:$0) } ?? []
        mode = Sampling(rawValue:defaults.string(forKey:"sampling2") ?? "") ?? .front
        menubar = defaults.bool(forKey:"menu2")
        notify = defaults.bool(forKey:"notify2")
        brewEnabled = defaults.bool(forKey:"brew2")
        dockerEnabled = defaults.bool(forKey:"docker2")
        known = defaults.stringArray(forKey:"known2").map(Set.init)
        if defaults.data(forKey:"preferences2") == nil, let old = defaults.dictionary(forKey:"displayNames") as? [String:String] {
            for (key,value) in old { preferences.rules[key] = Annotation(name:value) }
        }
    }

    private func persist<T:Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data,forKey:key) }
    }
    func rule(_ row: Service) -> Annotation { preferences.rules[row.annotationKey] ?? Annotation() }
    func name(_ row: Service) -> String { row.displayName.isEmpty ? row.guide.name.tr : row.displayName }
    func save(_ annotation: Annotation, for row: Service) {
        var copy = preferences
        copy.rules[row.annotationKey] = annotation == Annotation() ? nil : annotation
        do {
            preferences = try Preferences.decode(JSONEncoder().encode(copy))
            rename = nil
        } catch { show(error.localizedDescription,failure:true) }
    }
    func star(_ row: Service) {
        var change = rule(row)
        change.favorite.toggle()
        save(change,for:row)
    }
    var current: Service? { filtered.first { $0.id == selected } }
    var projects: [String] { Set(rows.map(\.projectName).filter { !$0.isEmpty }).sorted() }
    var search: String { query.trimmingCharacters(in:.whitespacesAndNewlines) }
    func choose(_ next: Scope) {
        scope = next
        project = ""
        order = []
        refilter()
    }
    func reveal(_ row: Service) {
        query = ""
        choose(.all)
        selected = row.id
        inspector = true
    }
    private func decorate() {
        rows = rows.map { row in
            var copy = row
            copy.annotate(rule(row))
            return copy
        }
        refilter()
    }
    private func refilter() {
        var items = scope.filter(rows,query:search)
        if scope == .projects && !project.isEmpty {
            guard projects.contains(project) else { project = ""; return }
            items = items.filter { $0.projectName == project }
        }
        if !order.isEmpty { items.sort(using:order) }
        filtered = items
        if scope == .ports {
            listeners = Listener.all(items,query:search).sorted(using:portOrder)
            listenerID = listener?.id ?? listeners.first?.id
        } else {
            listeners = []
            if !items.contains(where:{ $0.id == selected }) { selected = items.first?.id }
        }
    }
    func show(_ text: String, failure: Bool = false) {
        toast?.cancel()
        message = text
        failed = failure
        if !failure {
            toast = Task {
                do { try await Task.sleep(for:.seconds(4)) } catch { return }
                message = nil
            }
        }
    }
    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(IdleObservation.refresh)) } catch { return }
                guard let self else { return }
                if mode == .background || (mode == .front && NSApp.isActive) { refresh() }
            }
        }
    }
    private func integrationsChanged() {
        lastIntegration = .distantPast
        if !dockerEnabled { docker = IntegrationReport() }
        if !brewEnabled { brew = IntegrationReport() }
        if (!brewEnabled && scope == .brew) || (!dockerEnabled && scope == .containers) { choose(.overview) }
        refresh()
    }
    func resumeAfterConfirmation() {
        if needsRefresh && !applying && !reading { refresh() }
    }
    func refresh(force: Bool = false) {
        guard !reading, !applying, request == nil else { needsRefresh = true; return }
        reading = true
        needsRefresh = false
        let probe = force || Date().timeIntervalSince(lastIntegration) >= 60
        let useBrew = brewEnabled && probe, useDocker = dockerEnabled && probe
        if probe { lastIntegration = Date() }
        Task {
            defer {
                reading = false
                if needsRefresh { refresh() }
            }
            let start = Date()
            do {
                let (scan,b,d) = try await Task.detached(priority:.utility) {
                    let b = useBrew ? IntegrationReport.read(docker:false) : nil
                    let d = useDocker ? IntegrationReport.read(docker:true) : nil
                    return (try Inventory.snapshot(),b,d)
                }.value
                if let b, brewEnabled { brew = b }
                if let d, dockerEnabled { docker = d }
                elapsed = Date().timeIntervalSince(start)
                accept(scan,at:Date())
            } catch { self.error = error.localizedDescription.tr }
        }
    }
    func accept(_ scan: InventorySnapshot, at now: Date) {
        let prior = Dictionary(uniqueKeysWithValues:rows.map { ($0.id,$0) })
        var next = scan.observing(error == nil ? rows : [],at:now)
        skipped = scan.skipped
        inspectionWarning = scan.warning?.tr
        let files = Set(next.compactMap { $0.job?.file }).union(skipped)
        if let known {
            for file in files.subtracting(known) { record("新增启动项".tr,file,alert:true) }
        }
        if known != files { known = files; defaults.set(Array(files),forKey:"known2") }
        let liveIDs = Set(next.map(\.id))
        for id in timelines.keys where !liveIDs.contains(id) { timelines[id] = nil; failures[id] = nil }
        for i in next.indices {
            var row = next[i]
            let old = prior[row.id]
            row.annotate(rule(row))
            if row.suspect && !row.alerts.contains("疑似残留".tr) { row.alerts.append("疑似残留".tr) }
            row.containers = docker.items.filter { !$0.ports.isDisjoint(with:row.ports) }.map(\.id)
            timelines[row.id,default:Timeline()].record(&row,at:now,limits:preferences)
            if row.running { failures[row.id] = nil }
            if let issue = failures[row.id] { row.alerts.append(issue) }
            if let old, old.pid != row.pid {
                record(row.displayName, row.running ? "启动或重启".tr : "已停止".tr)
            }
            if let old, old.disabled != row.disabled, row.job != nil { record(row.displayName,"自启许可".tr + ": " + row.allowText.tr) }
            if updated != nil && !row.alerts.isEmpty && row.alerts != old?.alerts {
                record(row.displayName,row.alerts.joined(separator:" · "),failed:true,alert:true)
            }
            if let run = row.managed, run.remaining <= 120, (old?.managed?.remaining ?? Int.max) > 120 {
                record(row.displayName,"托管即将到期".tr,alert:true)
            }
            next[i] = row
        }
        if updated != nil && scan.warning == nil {
            for row in rows where !liveIDs.contains(row.id) && row.kind == .developer { record(name(row),"已离开列表".tr) }
        }
        rows = next
        updated = now
        error = nil
        refilter()
    }
    func record(_ title: String,_ detail: String,failed: Bool = false,alert: Bool = false) {
        history = [Activity(title:title,detail:detail,failed:failed)] + history.prefix(199)
        if notify && alert {
            let content = UNMutableNotificationContent()
            content.title = "后台服务台".tr
            content.body = "有新变化，请打开应用查看".tr
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:"desk",content:content,trigger:nil))
        }
    }
    func perform(_ request: Request) {
        guard !applying, !reading, error == nil else { return }
        self.request = nil
        guard let live = rows.first(where:{ $0.id == request.row.id }), live.important == request.row.important,
              scope.actions(for:live).contains(request.action),
              request.row.managed.map({ $0.secondsLeft(at:Date(),updated:updated) > 0 }) ?? true else {
            show("此项只读或状态已变化，请刷新。".tr,failure:true)
            refresh()
            return
        }
        applying = true
        Task {
            let title = name(request.row) + " · " + request.title
            do {
                let result = try await Task.detached {
                    if let next = request.next { return try Controller().sequence([request.action,next],row:request.row) }
                    return try Controller().apply(request.action,to:request.row)
                }.value
                record(title,result.tr)
                show(title + " · " + result.tr)
                failures[request.row.id] = nil
            } catch {
                let reason = error.localizedDescription.tr
                if request.action == .start || request.next == .start { failures[request.row.id] = reason }
                record(title,reason,failed:true)
                show(title + " · " + reason,failure:true)
            }
            applying = false
            refresh()
        }
    }
}
