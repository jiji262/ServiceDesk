import SwiftUI

extension Scope {
    var inspectionName: String { self == .residue ? "待核对" : rawValue }
    var inspectionHint: String {
        switch self {
        case .managed: return "由启动工具登记，到期或测试结束时自动回收。"
        case .observing: return "临时目录里的服务连续空闲 5 分钟后，会移到「待核对」。"
        default: return "仅提醒。请核对项目和测试状态，再决定是否需要关闭。"
        }
    }
    var emptyTitle: String {
        switch self {
        case .managed: return "当前没有托管任务"
        case .observing: return "暂无需要继续观察的服务"
        default: return "暂未发现疑似残留"
        }
    }
}

struct InspectionTabs: View {
    @ObservedObject var model: Store
    private let scopes: [Scope] = [.residue, .observing, .managed]

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Picker("查看范围", selection:Binding(get:{ model.scope }, set:model.choose)) {
                ForEach(scopes) { item in
                    Text(item.inspectionName.tr + "  " + (model.unavailable(item) ? "—" : String(model.rows.filter(item.includes).count))).tag(item)
                }
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth:.infinity,alignment:.leading)
            if model.inspectionWarning != nil { InspectionWarning(model:model) }
            else { Text(model.scope.inspectionHint.tr).foregroundStyle(.secondary) }
        }.font(.callout).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,20).padding(.bottom,16)
    }
}

struct InspectionGuide: View {
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                Text("判断依据").font(.title3.bold())
                rule("本机临时服务", "network",
                     "只观察当前用户的本机监听。父进程为 launchd（PID 1）、没有子进程，并排除已识别的启动项和托管任务。")
                rule("连续空闲", "clock",
                     "采样时 CPU 低于 1% 且没有已建立的 TCP 连接。已知测试入口可直接提示，其他临时目录里的开发服务需要连续观察 5 分钟。")
                rule("观察范围", "eye",
                     "只计算服务台打开期间的采样。检测到活动、实例变化或间隔超过 30 秒，空闲计时归零。")
                Divider()
                rule("托管任务", "timer",
                     "用 with-test-service 启动的任务会单独列出。即使关闭服务台，启动工具也会按时回收。")
            }.padding(20).frame(maxWidth:.infinity,alignment:.leading)
        }.background(Color.surface.opacity(0.52))
    }

    private func rule(_ heading: String, _ icon: String, _ body: String) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Label(heading.tr,systemImage:icon).font(.headline).foregroundStyle(Color.sea)
            Text(body.tr).lineSpacing(3).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
    }
}

extension Service {
    var parentText: String {
        guard let parent = members.first?.parent else { return "未知".tr }
        if parent == 1 { return "launchd (1) · 原父进程未知".tr }
        return (parentName ?? "未知".tr) + " (\(parent))"
    }

    var startText: String {
        guard let date = members.first?.started else { return "未知".tr }
        return Self.timestamp.string(from:date)
    }

    private static let timestamp: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier:"zh_CN")
        format.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return format
    }()

    var idleText: String {
        guard inspectionAvailable, networkKnown else { return "未知".tr }
        guard !external else { return "对外监听，不计时".tr }
        guard let seconds = quietSeconds else { return quietNow ? "未采样".tr : "有活动".tr }
        return seconds < 1 ? "刚开始".tr : Self.elapsed(Int(seconds))
    }

    static func elapsed(_ seconds: Int) -> String {
        let minutes = seconds / 60
        if minutes >= 60 { return String(format:"%ld时%ld分".tr,minutes / 60,minutes % 60) }
        if minutes > 0 { return String(format:"%ld分%ld秒".tr,minutes,seconds % 60) }
        return String(format:"%ld秒".tr,seconds)
    }
}

struct RemainingTime: View {
    let run: ManagedRun
    let updated: Date?

    var body: some View {
        TimelineView(.periodic(from:.now, by:1)) { tick in
            let value = run.secondsLeft(at:tick.date,updated:updated)
            Text(value > 0 ? Service.elapsed(value) : "待刷新".tr)
                .monospacedDigit().foregroundStyle(value < 60 ? Color.orange : .primary)
        }
    }
}

struct InspectionNote: View {
    let row: Service
    private var heading: String {
        if row.managed != nil { return "自动回收" }
        return row.suspect ? "建议核对测试是否已结束" : "正在观察"
    }

    private var advice: String {
        if row.managed != nil { return "任务结束或到期后，由启动工具回收同组进程。需要继续测试时可延长时间。" }
        if row.reclaimable { return "匹配已知测试入口，仅监听本机。请先核实测试已结束，再到「清理候选」手动处理。" }
        if row.temporary { return "匹配已知测试入口，暂时无法核对进程组。请在原项目中检查运行状态。" }
        if !row.suspect { return "进程使用临时目录，仅监听本机。连续空闲 5 分钟后才会提示核对。" }
        return "临时目录中的开发服务已连续空闲至少 5 分钟。请检查所属项目和终端，确认用途后从原工具关闭。"
    }

    var body: some View {
        let color: Color = row.suspect ? .orange : .sea
        VStack(alignment:.leading,spacing:6) {
            Label(heading.tr,systemImage:row.suspect ? "magnifyingglass" : "clock").font(.headline)
            Text(advice.tr).lineSpacing(2).font(.callout)
            Text("仅统计未对外监听、CPU 低于 1% 且无已建立 TCP 连接的连续采样时间。")
                .font(.caption).foregroundStyle(.secondary)
        }.fixedSize(horizontal:false,vertical:true).padding(12).frame(maxWidth:.infinity,alignment:.leading)
            .background(color.opacity(0.09),in:RoundedRectangle(cornerRadius:10))
    }
}
