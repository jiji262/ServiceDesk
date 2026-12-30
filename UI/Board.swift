import SwiftUI

struct Board: View {
    @ObservedObject var model: Store
    @FocusState private var searching: Bool
    @Environment(\.scenePhase) private var phase
    @AppStorage("compact") private var compact = false
    @SceneStorage("serviceColumns") private var columns = TableColumnCustomization<Service>()
    private var listing: Bool { ![Scope.overview,.history].contains(model.scope) }

    var body: some View {
        HSplitView {
            Navigation(model:model).frame(minWidth:186,idealWidth:205,maxWidth:238)
            work.frame(minWidth:480,maxWidth:.infinity,maxHeight:.infinity)
            if listing && model.inspector {
                selection.frame(minWidth:315,idealWidth:355,maxWidth:620)
            }
        }.background(Color.paper).frame(minWidth:1030,minHeight:620).tint(.sea)
            .onChange(of:phase) { _, new in if new == .active && model.mode == .front { model.refresh() } }
            .sheet(item:$model.request,onDismiss:model.resumeAfterConfirmation) { Confirm(model:model,request:$0) }
            .sheet(item:$model.rename) { EditName(model:model,row:$0) }
            .background(shortcuts)
    }
    private var shortcuts: some View {
        Group {
            Button("搜索") { if !listing { model.choose(.all) }; searching = true }.keyboardShortcut("f")
            Button("全局搜索") { model.choose(.all); searching = true }.keyboardShortcut("f",modifiers:[.command,.shift])
            if let row = model.current, !searching {
                Button("复制服务信息") { copyInfo(row) }.keyboardShortcut("c",modifiers:[.command,.option])
                Button("复制地址") { copy(address(row)) }.keyboardShortcut("c",modifiers:[.command,.shift]).disabled(row.ports.isEmpty)
                Button("打开网页") { open(row) }.keyboardShortcut("o").disabled(webURL(row) == nil)
            }
        }.hidden().frame(width:0,height:0)
    }
    private var work: some View {
        VStack(spacing:0) {
            HStack {
                Text(model.scope.rawValue.tr).font(.title2.bold())
                if listing {
                    let count = model.scope == .ports ? Set(model.listeners.map(\.port)).count : model.filtered.count
                    Text(model.unavailable(model.scope) ? "—" : String(count)).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                if model.reading || model.applying { ProgressView().controlSize(.small) }
                if listing {
                    Button {
                        if model.scope == .ports { model.portOrder = [KeyPathComparator(\.port)] }
                        else { model.order = [] }
                    } label: { Image(systemName:"arrow.uturn.backward") }.help("默认顺序").disabled(model.scope != .ports && model.order.isEmpty)
                    Button { model.inspector.toggle() } label: { Image(systemName:"sidebar.right") }.keyboardShortcut("i").help("详情")
                }
                Button { model.refresh(force:true) } label: { Label("刷新",systemImage:"arrow.clockwise") }.keyboardShortcut("r").disabled(model.reading || model.applying)
            }.padding(16)
            if let error = model.error { note(error,true) }
            if let message = model.message { note(message,model.failed,close:true) }
            if model.scope == .overview { Overview(model:model) }
            else if model.scope == .history { HistoryView(model:model) }
            else { results }
            Divider()
            HStack {
                if let stamp = model.updated {
                    Text(stamp.formatted(date:.omitted,time:.standard) + String(format:" · %.2fs",model.elapsed)).monospacedDigit()
                }
                Spacer()
                Picker("采样",selection:$model.mode) {
                    ForEach(Sampling.allCases,id:\.self) { Text($0.rawValue.tr) }
                }.fixedSize().controlSize(.small)
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal,15).frame(height:36)
        }
    }
    private func note(_ value: String,_ warning: Bool,close: Bool = false) -> some View {
        HStack {
            Image(systemName:warning ? "exclamationmark.triangle" : "checkmark.circle")
            Text(value).font(.callout).textSelection(.enabled)
            Spacer()
            if close { Button { model.message = nil } label: { Image(systemName:"xmark") }.buttonStyle(.plain) }
        }.padding(9).background((warning ? Color.orange : .sea).opacity(0.12)).padding(.horizontal,14).padding(.bottom,8)
    }
    @ViewBuilder private var results: some View {
        HStack {
            Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
            TextField("名称、项目、port:5173、pid:123",text:$model.query).textFieldStyle(.plain).focused($searching)
                .onExitCommand { model.query = ""; searching = false }
            if !model.query.isEmpty { MiniButton(icon:"xmark.circle.fill",help:"清空搜索") { model.query = "" } }
            if model.scope != .all { Button("全局搜索") { model.choose(.all); searching = true }.buttonStyle(.link) }
        }.padding(9).background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:8)).padding(.horizontal,14).padding(.bottom,12)
        if model.scope.isInspection { InspectionTabs(model:model) }
        if model.scope == .review { Text("没有活跃连接也可能有后台任务，请先核实用途。").font(.callout).padding(.bottom,8) }
        if model.scope == .projects { ProjectSummary(model:model) }
        if model.scope == .attention { SkippedFiles(model:model) }
        if model.scope == .containers || model.scope == .brew { IntegrationView(report:model.scope == .brew ? model.brew : model.docker,model:model) }
        if model.scope == .ports { PortTable(model:model) }
        else { serviceTable }
    }
    private var startSort: KeyPathComparator<Service> {
        model.scope.isInspection ? KeyPathComparator(\.startOrder) : KeyPathComparator(\.cpu)
    }
    private var lastSort: KeyPathComparator<Service> {
        model.scope.isInspection ? KeyPathComparator(\.idleOrder) : KeyPathComparator(\.rss)
    }
    private var lastTitle: String {
        model.scope.isInspection ? (model.scope == .managed ? "剩余时间".tr : "连续空闲".tr) : "内存".tr
    }
    private var serviceTable: some View {
        Table(model.filtered,selection:$model.selected,sortOrder:$model.order,columnCustomization:$columns) {
            TableColumn("服务",value:\.displayName) { row in
                HStack(spacing:6) {
                    if !compact { Symbol(row:row,size:26) }
                    VStack(alignment:.leading,spacing:2) {
                        Text(row.displayName).fontWeight(.medium)
                        if !compact { Text(row.alerts.first ?? row.subtitle).font(.caption).foregroundStyle(.secondary) }
                    }.lineLimit(1).truncationMode(.middle)
                    if row.favorite { Image(systemName:"star.fill").font(.caption) }
                }.frame(height:compact ? 24 : 42).help(row.alerts.first ?? row.label)
            }.width(min:110,ideal:195).customizationID("service")
            TableColumn("状态",value:\.stateLabel) { row in Status(row:row,scope:model.scope) }.width(min:70,ideal:114).customizationID("state")
            TableColumn("PID",value:\.sortedPID) { row in Text(row.pid.map(String.init) ?? "—") }.width(min:40,ideal:56).customizationID("pid")
            TableColumn("端口",value:\.firstPort) { row in Text(row.portText.tr).lineLimit(1).help(row.portText.tr) }.width(min:44,ideal:68).customizationID("ports")
            TableColumn(model.scope.isInspection ? "启动时间".tr : "CPU",sortUsing:startSort) { row in
                if model.scope.isInspection { Text(row.members.first?.started == nil ? "—" : String(row.startText.dropFirst(5).prefix(11))).help(row.startText) }
                else { Text(row.members.isEmpty ? "—" : String(format:"%.1f%%",row.cpu)) }
            }.width(min:50,ideal:86).customizationID(model.scope.isInspection ? "start" : "cpu")
            TableColumn(lastTitle,sortUsing:lastSort) { row in
                if !model.scope.isInspection { Text(row.members.isEmpty ? "—" : memoryText(row.rss)) }
                else if let run = row.managed { RemainingTime(run:run,updated:model.updated) }
                else { Text(row.idleText) }
            }.width(min:70,ideal:90).customizationID(model.scope.isInspection ? "idle" : "rss")
        }.monospacedDigit().contextMenu(forSelectionType:String.self) { ids in
            if let row = model.filtered.first(where:{ ids.contains($0.id) }) { menu(row) }
        }.overlay { if model.filtered.isEmpty { EmptyResults(model:model) } }
    }
    @ViewBuilder private var selection: some View {
        if let row = model.current { Detail(model:model,row:row).id(row.id) }
        else if model.scope.isInspection { InspectionGuide() }
        else { Text("无选中服务").foregroundStyle(.secondary).frame(maxWidth:.infinity,maxHeight:.infinity) }
    }
    private func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value,forType:.string)
        model.show("已复制".tr)
    }
    private func copyInfo(_ row: Service) { copy([row.displayName,row.label,row.subtitle].joined(separator:" · ")) }
    private func address(_ row: Service) -> String { model.listener?.address ?? row.addresses.first ?? "localhost:\(row.firstPort)" }
    private func webURL(_ row: Service) -> URL? {
        guard row.networkKnown, model.error == nil else { return nil }
        let confirmed = model.rule(row).httpPorts
        if let item = model.listener { return confirmed.contains(item.port) ? item.url : nil }
        return row.ports.filter(confirmed.contains).compactMap(row.localHTTP).first
    }
    private func open(_ row: Service) { if let url = webURL(row) { NSWorkspace.shared.open(url) } }
    @ViewBuilder private func menu(_ row: Service) -> some View {
        Button("复制服务信息") { copyInfo(row) }
        if let pid = row.pid { Button("复制 PID") { copy(String(pid)) } }
        if !row.ports.isEmpty {
            Button("复制端口") { copy(row.portText) }
            Button("复制地址") { copy(address(row)) }
            Button("打开网页") { open(row) }.disabled(webURL(row) == nil)
        }
        if row.folder.hasPrefix("/") { Button("打开目录") { NSWorkspace.shared.selectFile(nil,inFileViewerRootedAtPath:row.folder) } }
        Divider()
        Button(row.favorite ? "取消收藏".tr : "收藏".tr) { model.star(row) }
        Button("编辑服务信息") { model.rename = row }
    }
}
