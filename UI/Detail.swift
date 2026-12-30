import SwiftUI

struct Detail: View {
    @ObservedObject var model: Store
    let row: Service

    var body: some View {
        VStack(spacing:0) {
            ScrollView {
                VStack(alignment:.leading,spacing:17) {
                    header
                    Divider()
                    if model.scope.isInspection || row.managed != nil { inspection }
                    details
                    if row.running { resources }
                    if !model.scope.isInspection { impact }
                    source
                }.padding(20).frame(maxWidth:.infinity,alignment:.leading)
            }
            Divider()
            controls
        }.background(Color.surface.opacity(0.52))
    }

    private var header: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Symbol(row:row,size:43)
                Spacer()
                Status(row:row,scope:model.scope)
            }
            VStack(alignment:.leading,spacing:6) {
                HStack {
                    Text(model.name(row)).font(.system(size:19,weight:.bold)).textSelection(.enabled)
                    if row.job != nil {
                        MiniButton(icon:"pencil",help:"自定义名称") { model.rename = row }
                    }
                }
                Text(row.guide.purpose).foregroundStyle(.secondary).lineSpacing(2)
            }
            HStack(spacing:3) {
                Text(row.label).font(.system(size:11,design:.monospaced)).textSelection(.enabled)
                Spacer(minLength:0)
                copy(row.label)
            }
        }
    }

    private var inspection: some View {
        VStack(alignment:.leading,spacing:9) {
            if !row.project.isEmpty { pathRow("所属项目",row.project) }
            if let run = row.managed {
                HStack(spacing:4) {
                    pair("托管 ID",run.id)
                    copy(run.id)
                }
                if let pid = run.checkPID { pair("测试 PID",String(pid)) }
                HStack {
                    Text("预计剩余").foregroundStyle(.secondary)
                    Spacer()
                    RemainingTime(run:run,updated:model.updated).fontWeight(.medium)
                }.font(.system(size:12))
            }
            pair("启动时间",row.startText)
            pair("父进程",row.parentText)
            pair("连续空闲",row.idleText)
            InspectionNote(row:row)
        }
    }

    private var details: some View {
        VStack(alignment:.leading,spacing:9) {
            pair("来源",row.kind.rawValue)
            if let job = row.job {
                pair("触发条件",job.schedule)
                pair("自启许可",row.allowText + "（launchd）")
                pair("注册状态",row.registration.loaded.map { $0 ? "已加载" : "未加载" } ?? "未知")
                if let runs = row.registration.runs { pair("启动次数",runs) }
                if let status = row.registration.exit, status != "(never exited)" { pair("上次退出",status) }
            }
            if let pid = row.pid { pair("进程 PID",String(pid)) }
            if let p = row.members.first {
                pair("运行时长",duration(p.uptime))
                if row.job == nil && row.managed == nil && !model.scope.isInspection {
                    pair("父进程 PID",String(p.parent))
                }
            }
            if row.running {
                pair("监听端口", row.portText)
                pair(row.members.count > 1 ? "TCP 连接（含子进程）" : "TCP 连接",row.networkKnown ? "\(row.active) 条" : "未知")
            }
        }
    }

    private func duration(_ raw: String) -> String {
        let units = raw.split(separator:"-")
        let clock = String(units.last ?? "")
        let time = clock.count == 5 ? "00:" + clock : clock
        return units.count == 2 ? "\(units[0]) 天 " + time : time
    }

    private func pair(_ key: String, _ value: String) -> some View {
        HStack(alignment:.firstTextBaseline) {
            Text(key).foregroundStyle(.secondary).fixedSize()
            Spacer(minLength:12)
            Text(value).monospacedDigit().multilineTextAlignment(.trailing).textSelection(.enabled)
        }.font(.system(size:12))
    }

    @ViewBuilder private var resources: some View {
        if !row.members.isEmpty {
            VStack(alignment:.leading,spacing:8) {
                Divider()
                HStack {
                    Text(row.members.count > 1 ? "资源占用（含子进程）" : "资源占用").font(.headline)
                    Spacer()
                    Text("\(row.members.count) 个进程").font(.caption).foregroundStyle(.secondary)
                }
                pair("CPU",String(format:"%.1f%%",row.cpu))
                pair("驻留内存",memoryText(row.rss))
                if let bytes = row.footprint { pair("内存足迹",memoryText(bytes)) }
                if row.members.count > 1 {
                    DisclosureGroup("进程明细") {
                        ForEach(row.members, id:\.pid) { p in pair(p.binary, "PID \(p.pid)") }
                    }.font(.caption)
                }
            }
        }
    }

    private var impact: some View {
        VStack(alignment:.leading,spacing:7) {
            Label(row.reclaimable ? "可优先核对" : "停用影响", systemImage:"info.circle").font(.headline).foregroundStyle(Color.sea)
            Text(row.guide.impact).lineSpacing(2).font(.callout).fixedSize(horizontal:false,vertical:true)
            if row.reclaimable {
                Text("当前无活跃 TCP 连接，原父进程已退出或已脱离。").font(.caption).foregroundStyle(.secondary)
            }
            if row.conflict { Text("启动配置与已加载的服务不一致或标识冲突，此项只读。").foregroundStyle(.orange) }
            if row.registration.pending { Text("系统正延后调度，已加载不代表按时执行。").foregroundStyle(.secondary) }
        }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color.sea.opacity(0.075),in:RoundedRectangle(cornerRadius:10))
    }

    private var source: some View {
        VStack(alignment:.leading,spacing:10) {
            if !row.script.isEmpty { pathRow("入口脚本",row.script) }
            if !row.folder.isEmpty && (row.folder != row.project || (!model.scope.isInspection && row.managed == nil)) {
                pathRow("工作目录",row.folder)
            }
            if let job = row.job {
                pathRow("启动配置",job.file)
                pathRow("执行程序",job.executable)
                pair("所属域",job.domain)
            } else if let path = row.members.first?.path { pathRow("执行程序",path) }
            if row.running {
                Text("端口与连接仅统计当前权限可见的 TCP 套接字。驻留内存与内存足迹均不等于可回收内存。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func pathRow(_ heading: String, _ path: String) -> some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:5) {
                Text(heading).font(.callout.weight(.medium))
                Spacer()
                if path.hasPrefix("/") {
                    MiniButton(icon:"folder",help:"在访达中显示") {
                        if FileManager.default.fileExists(atPath:path) {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:path)])
                        } else { model.message = "此路径已不存在。" }
                    }
                }
                copy(path)
            }
            Text((path as NSString).abbreviatingWithTildeInPath)
                .font(.system(size:11,design:.monospaced)).foregroundStyle(.secondary)
                .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
        }
    }

    private func copy(_ value: String) -> some View {
        MiniButton(icon:model.copied == value ? "checkmark" : "doc.on.doc",help:"复制") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value,forType:.string)
            model.copied = value
            DispatchQueue.main.asyncAfter(deadline:.now()+1.5) { if model.copied == value { model.copied = nil } }
        }
    }

    private var controls: some View {
        let actions = model.scope.actions(for:row)
        return HStack(spacing:8) {
            if model.scope.isInspection && row.managed == nil {
                Label("仅提醒 · 不会自动停止",systemImage:"lock").foregroundStyle(.secondary).font(.callout)
            } else if actions.isEmpty {
                Label("只读 · 请通过所属应用管理", systemImage:"lock").foregroundStyle(.secondary).font(.callout)
            } else {
                ForEach(actions) { op in
                    Button(op.rawValue) { model.request = Request(row:row,action:op) }
                        .foregroundStyle([.stop,.terminate,.finishRun].contains(op) ? Color.red : .primary)
                        .help(op.detail)
                }
            }
        }.disabled(model.reading || model.applying || model.error != nil)
            .frame(maxWidth:.infinity).padding(.vertical,14).controlSize(.regular)
    }
}
