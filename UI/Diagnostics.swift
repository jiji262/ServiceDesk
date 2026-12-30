import SwiftUI
import Charts

struct Trends: View {
    let samples: [Sample]
    @ViewState private var minutes = 15
    @ViewState private var metric = 0
    @ViewState private var selected: Date?
    @Environment(\.colorScheme) private var scheme
    private var unit: String { ["%","MiB","TCP"][metric] }
    private var color: Color { scheme == .dark ? Color(red:137/255,green:145/255,blue:1) : Color(red:72/255,green:82/255,blue:186/255) }
    private func value(_ sample:Sample) -> Double? {
        switch metric {
        case 0: return sample.cpu
        case 1: return sample.mib
        default: return sample.connections.map(Double.init)
        }
    }
    private func label(_ n: Double) -> String { String(format:metric == 2 ? "%.0f" : "%.1f",n) + " " + unit }
    var body: some View {
        let cutoff = Date().addingTimeInterval(Double(-60 * minutes))
        let points = samples.filter { $0.id >= cutoff && value($0) != nil }
        let values = points.compactMap(value)
        VStack(alignment:.leading,spacing:12) {
            Text("资源历史").font(.headline)
            Picker("范围",selection:$minutes) { Text("15 min").tag(15); Text("1 h").tag(60); Text("24 h").tag(1440) }.pickerStyle(.segmented).labelsHidden()
            Picker("指标",selection:$metric) { Text("CPU").tag(0); Text("RSS").tag(1); Text("TCP").tag(2) }.pickerStyle(.segmented).labelsHidden()
            if let peak = values.max() {
                Text("峰值".tr + " " + label(peak) + " · " + "平均".tr + " " + label(values.reduce(0,+) / Double(values.count))).font(.caption.monospacedDigit())
                let counts = Dictionary(grouping:points,by:\.segment).mapValues(\.count)
                Chart(points) { point in
                    LineMark(x:.value("Time",point.id),y:.value(unit,value(point) ?? 0),series:.value("Segment",point.segment)).foregroundStyle(color)
                    if point.id == selected || counts[point.segment] == 1 {
                        PointMark(x:.value("Time",point.id),y:.value(unit,value(point) ?? 0)).foregroundStyle(color)
                    }
                }.chartYScale(domain:0...max(1,peak * 1.05))
                    .chartXAxis {
                        AxisMarks(values:.automatic(desiredCount:3)) { value in
                            AxisGridLine()
                            AxisValueLabel(anchor:.top) {
                                if let date = value.as(Date.self) { Text(date.formatted(date:.omitted,time:.standard)) }
                            }
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position:.trailing,values:.automatic(desiredCount:4)) { value in
                            AxisGridLine()
                            AxisValueLabel(anchor:.leading) {
                                if let n = value.as(Double.self) { Text(n.formatted(.number.precision(.fractionLength(0...2)))) }
                            }
                        }
                    }.frame(height:150)
                    .chartOverlay { proxy in
                        GeometryReader { proxyView in
                            Rectangle().fill(.clear).contentShape(Rectangle()).onContinuousHover { hover in
                                if case let .active(location) = hover, let plot = proxy.plotFrame,
                                   let date:Date = proxy.value(atX:location.x - proxyView[plot].minX) {
                                    selected = points.min { abs($0.id.timeIntervalSince(date)) < abs($1.id.timeIntervalSince(date)) }?.id
                                }
                            }
                        }
                    }
                let index = points.firstIndex { $0.id == selected } ?? points.count - 1
                HStack {
                    Button { selected = points[index-1].id } label: { Image(systemName:"chevron.left") }.disabled(index == 0).help("上一个采样")
                    Spacer()
                    Text(points[index].id.formatted(date:.omitted,time:.standard) + " · " + label(values[index])).monospacedDigit()
                    Spacer()
                    Button { selected = points[index+1].id } label: { Image(systemName:"chevron.right") }.disabled(index == points.count-1).help("下一个采样")
                }
            } else { Text("暂无采样") }
            Text("仅本次运行，最多 24 小时。间断或更换进程时分段。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
    }
}

struct Logs: View {
    let paths: [String]
    @ViewState private var path = ""
    @ViewState private var text = ""
    @ViewState private var query = ""
    @ViewState private var follow = false
    private var filtered: String {
        query.isEmpty ? text : text.components(separatedBy:"\n").filter { $0.localizedCaseInsensitiveContains(query) }.joined(separator:"\n")
    }
    var body: some View {
        if paths.isEmpty { Text("启动配置未指定日志文件").foregroundStyle(.secondary) }
        else {
            VStack(alignment:.leading,spacing:9) {
                Text("最近 300 行，最多 64 KiB。常见敏感行已遮蔽，分享前请复核。").font(.caption)
                Picker("日志",selection:$path) { ForEach(Set(paths).sorted(),id:\.self) { Text(($0 as NSString).lastPathComponent).tag($0) } }.help(path)
                Text(path).font(.caption).textSelection(.enabled)
                HStack {
                    Toggle("跟随",isOn:$follow)
                    Button("刷新") { Task { await load(path) } }
                    Button("访达") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:path)]) }
                }
                TextField("搜索",text:$query)
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(filtered.isEmpty ? "暂无记录".tr : filtered).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                        Color.clear.frame(height:1).id("end")
                    }.frame(height:300).onChange(of:text) { _,_ in if follow { proxy.scrollTo("end") } }
                }
            }.onChange(of:paths,initial:true) { _,list in path = list.first ?? "" }
                .onChange(of:path) { _,_ in text = "" }
                .task(id:path + String(follow)) {
                    let target = path
                    guard paths.contains(target) else { return }
                    repeat {
                        await load(target)
                        if !follow { break }
                        do { try await Task.sleep(for:.seconds(3)) } catch { break }
                    } while !Task.isCancelled
                }
        }
    }
    private func load(_ target: String) async {
        let result = await Task.detached { () -> String in
            do { return try LogTail.read(target) } catch { return error.localizedDescription }
        }.value
        if !Task.isCancelled && path == target { text = result }
    }
}
