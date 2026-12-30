import SwiftUI

struct Overview: View {
    @ObservedObject var model: Store
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                HStack(spacing:20) {
                    ForEach([Scope.live,.ports,.attention,.managed]) { scope in
                        let rows = model.rows.filter(scope.includes)
                        let value = scope == .ports ? Set(rows.flatMap(\.ports)).count : rows.count + (scope == .attention ? model.skipped.count : 0)
                        let unknown = model.unavailable(scope)
                        Button { model.query = ""; model.choose(scope) } label: {
                            Label(scope.rawValue.tr,systemImage:scope.icon)
                            Text(unknown ? "—" : String(value)).font(.headline.monospacedDigit())
                        }.buttonStyle(.plain)
                    }
                    Spacer()
                }
                Divider()
                Text("需要关注").font(.headline)
                if model.inspectionWarning != nil { InspectionWarning(model:model) }
                SkippedFiles(model:model)
                let issues = model.rows.filter(Scope.attention.includes)
                if issues.isEmpty && model.skipped.isEmpty && model.inspectionWarning == nil && model.error == nil {
                    Text(model.updated == nil ? "正在读取本机服务…".tr : "未发现异常".tr).foregroundStyle(.secondary)
                }
                ForEach(issues.prefix(6)) { row in
                    Button { model.reveal(row) } label: {
                        HStack { Text(row.displayName).bold(); Text(row.alerts.joined(separator:" · ")).lineLimit(1).foregroundStyle(.secondary); Spacer(); Image(systemName:"chevron.right") }
                    }.buttonStyle(.plain)
                }
                Divider()
                HStack(alignment:.top,spacing:36) {
                    ranking(cpu:true)
                    ranking(cpu:false)
                }
                Divider()
                Text("最近变化").font(.headline)
                ActivityList(entries:Array(model.history.prefix(8)))
            }.padding(20)
        }
    }
    private func ranking(cpu: Bool) -> some View {
        VStack(alignment:.leading,spacing:12) {
            Button {
                model.query = ""
                model.choose(.live)
                model.order = cpu ? [KeyPathComparator(\.cpu,order:.reverse)] : [KeyPathComparator(\.rss,order:.reverse)]
            } label: { Label(cpu ? "CPU" : "驻留内存".tr,systemImage:"arrow.down") }.buttonStyle(.plain).font(.headline)
            let sorted = model.rows.filter { !$0.members.isEmpty }.sorted { cpu ? $0.cpu > $1.cpu : $0.rss > $1.rss }
            ForEach(sorted.prefix(5)) { row in
                Button { model.reveal(row) } label: {
                    HStack {
                        Symbol(row:row,size:22)
                        Text(row.displayName).lineLimit(1)
                        Spacer()
                        Text(cpu ? String(format:"%.1f%%",row.cpu) : memoryText(row.rss)).monospacedDigit()
                    }
                }.buttonStyle(.plain)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct ActivityList: View {
    let entries: [Activity]
    var body: some View {
        if entries.isEmpty { Text("暂无记录").foregroundStyle(.secondary) }
        ForEach(entries) { entry in
            HStack(alignment:.firstTextBaseline) {
                Text(entry.date.formatted(date:.abbreviated,time:.standard)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Text(entry.title).bold()
                Text(entry.detail).foregroundStyle(entry.failed ? Color.orange : .secondary).textSelection(.enabled)
                Spacer()
            }
        }
    }
}

struct HistoryView: View {
    @ObservedObject var model: Store
    @ViewState private var confirm = false
    var body: some View {
        HStack {
            Text("本机保留最近 200 条变化及操作").foregroundStyle(.secondary)
            Spacer()
            Button("清空记录") { confirm = true }.confirmationDialog("清空记录？",isPresented:$confirm) {
                Button("清空记录",role:.destructive) { model.history = [] }
            }
        }.padding(.horizontal)
        ScrollView { LazyVStack(alignment:.leading,spacing:14) { ActivityList(entries:model.history) }.padding() }
    }
}

struct ProjectSummary: View {
    @ObservedObject var model: Store
    var body: some View {
        let members = Dictionary(model.filtered.flatMap(\.members).map { ($0.pid,$0) },uniquingKeysWith:{ first,_ in first })
        VStack(alignment:.leading,spacing:8) {
            Picker("项目",selection:$model.project) {
                Text("全部").tag("")
                ForEach(model.projects,id:\.self) { Text(($0 as NSString).abbreviatingWithTildeInPath) }
            }
            Text(String(format:"CPU %.1f%% · ",members.values.reduce(0) { $0 + $1.cpu }) + memoryText(members.values.reduce(0) { $0 + $1.rss }) + " · TCP " + Set(model.filtered.flatMap(\.ports)).sorted().map(String.init).joined(separator:", ")).font(.caption.monospacedDigit()).textSelection(.enabled)
        }.padding(.horizontal).padding(.bottom,10)
    }
}

struct SkippedFiles: View {
    @ObservedObject var model: Store
    var body: some View {
        if !model.skipped.isEmpty {
            DisclosureGroup("无法读取的启动配置".tr + " (\(model.skipped.count))") {
                ScrollView { Text(model.skipped.joined(separator:"\n")).textSelection(.enabled) }.frame(maxHeight:110)
            }.padding(.horizontal)
        }
    }
}

struct IntegrationView: View {
    let report: IntegrationReport
    @ObservedObject var model: Store
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            if let error = report.error { Text(error).foregroundStyle(.orange) }
            else if report.items.isEmpty { Text("暂无记录") }
            else {
                ScrollView {
                    VStack(alignment:.leading) {
                        ForEach(report.items.filter { item in
                            let key = model.scope == .brew ? "homebrew.mxcl." + item.id : item.id
                            return model.search.isEmpty || (key + " " + item.detail).localizedCaseInsensitiveContains(model.search)
                        }) { item in
                            HStack {
                                Text(item.id).bold(); Text(item.detail).foregroundStyle(.secondary); Spacer()
                                Button("关联服务") {
                                    model.query = model.scope == .brew ? "homebrew.mxcl." + item.id : item.id
                                }.buttonStyle(.link)
                            }.textSelection(.enabled)
                        }
                    }
                }.frame(maxHeight:150)
            }
            Text("下方仅显示本机匹配项，容器按已发布 TCP 端口关联。").font(.caption).foregroundStyle(.secondary)
        }.padding(.horizontal).padding(.bottom,10)
    }
}

struct EmptyResults: View {
    @ObservedObject var model: Store
    var body: some View {
        VStack(spacing:12) {
            if model.reading && model.updated == nil { ProgressView("正在读取本机服务…") }
            else if model.unavailable(model.scope) {
                Text("本次检查未完成")
                Button("重新检查") { model.refresh(force:true) }
            } else if model.search.isEmpty {
                Text(model.scope.isInspection ? model.scope.emptyTitle.tr : "此分组暂无服务".tr)
            } else {
                Text("当前分组没有匹配结果")
                let count = Scope.all.filter(model.rows,query:model.search).count
                if count > 0 && model.scope != .all { Button("全部服务".tr + " (\(count))") { model.choose(.all) } }
                Button("清空搜索") { model.query = "" }
            }
        }.foregroundStyle(.secondary)
    }
}
