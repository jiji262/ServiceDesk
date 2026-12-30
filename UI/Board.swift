import SwiftUI

struct Board: View {
    @ObservedObject var model: Store
    @FocusState var searching: Bool
    @Environment(\.scenePhase) private var phase

    var body: some View {
        HStack(spacing:0) {
            Navigation(model:model)
            Divider()
            work
            Divider()
            selection.frame(width:340)
        }.background(Color.paper).frame(minWidth:1060,minHeight:620)
            .tint(.sea)
            .onAppear { if model.updated == nil { model.refresh() } }
            .onChange(of:phase) { _, new in
                if new == .active, model.periodic { model.refresh() }
            }
            .task { await refreshLoop() }
            .sheet(item:$model.request) { request in Confirm(model:model, request:request) }
            .sheet(item:$model.rename) { row in EditName(model:model, row:row) }
    }

    private func refreshLoop() async {
        while !Task.isCancelled {
            do { try await Task.sleep(for:.seconds(IdleObservation.refresh)) } catch { return }
            if NSApp.isActive, model.periodic { model.refresh() }
        }
    }

    private var work: some View {
        VStack(spacing:0) {
            toolbar
            if let error = model.error { note(error, failure:true) }
            if let message = model.message { note(message) }
            if model.scope.isInspection { InspectionTabs(model:model) }
            if model.scope == .review {
                Text("先核实是否仍在使用。没有活跃 TCP 连接也可能有后台任务。")
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading)
                    .padding(.horizontal,20).padding(.bottom,11)
            }
            headings
            results
            Divider()
            footer
        }
    }

    private var toolbar: some View {
        VStack(spacing:14) {
            HStack(alignment:.center,spacing:10) {
                Text(model.scope.isInspection ? Scope.residue.rawValue : model.scope.rawValue).font(.system(size:23,weight:.bold))
                if !model.scope.isInspection || !model.query.isEmpty {
                    Text("\(model.filtered.count) 项").foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                if model.reading || model.applying { ProgressView().controlSize(.small) }
                if !model.scope.isInspection { sortMenu }
                Button { model.refresh() } label: { Label("刷新",systemImage:"arrow.clockwise") }
                    .keyboardShortcut("r").disabled(model.reading || model.applying)
            }
            HStack(spacing:7) {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField(model.scope.isInspection ? "搜索项目、脚本、端口、PID 或托管 ID" : "在当前分组搜索名称、脚本、端口或 PID",text:$model.query)
                    .textFieldStyle(.plain).focused($searching)
                if !model.query.isEmpty {
                    MiniButton(icon:"xmark.circle.fill",help:"清空搜索") { model.query = "" }
                }
                Button("搜索") { searching = true }.keyboardShortcut("f").hidden().frame(width:0)
            }.padding(.horizontal,11).frame(height:35)
                .background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:9))
                .overlay(RoundedRectangle(cornerRadius:9).stroke(searching ? Color.sea : .clear))
        }.padding(20)
    }

    private var sortMenu: some View {
        Menu {
            Picker("服务排序",selection:$model.order) {
                ForEach(Order.allCases,id:\.self) { Text($0.rawValue) }
            }
        } label: { Label("排序",systemImage:"arrow.up.arrow.down") }
            .menuStyle(.borderlessButton).fixedSize()
    }

    private var headings: some View {
        HStack(spacing:8) {
            Text("服务 / 进程").frame(maxWidth:.infinity,alignment:.leading)
            Text("状态").frame(width:72,alignment:.leading)
            if model.scope.isInspection {
                Text("启动时间").frame(width:80,alignment:.trailing)
                Text(model.scope == .managed ? "剩余时间" : "连续空闲").frame(width:77,alignment:.trailing)
            } else {
                Button("CPU") { model.order = .cpu }.frame(width:57,alignment:.trailing)
                Button("驻留内存") { model.order = .rss }.frame(width:84,alignment:.trailing)
            }
        }.buttonStyle(.plain).font(.system(size:11,weight:.medium)).foregroundStyle(.secondary)
            .padding(.horizontal,23).padding(.bottom,9)
    }

    private var results: some View {
        let list = model.filtered
        return ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing:2) {
                    ForEach(list) { row in cell(row).id(row.id) }
                }.padding(.horizontal,10).padding(.bottom,10)
            }.overlay { if list.isEmpty { empty } }
                .onChange(of:model.scope) { _,_ in if let first = model.filtered.first { scroll.scrollTo(first.id,anchor:.top) } }
                .onChange(of:model.query) { _,_ in model.selected = model.filtered.first?.id }
                .onChange(of:model.order) { _,_ in
                    model.selected = model.filtered.first?.id
                    if let id = model.selected { scroll.scrollTo(id,anchor:.top) }
                }
        }
    }

    private func cell(_ row: Service) -> some View {
        let selected = row.id == model.selected
        return Button { model.selected = row.id } label: {
            HStack(spacing:8) {
                Symbol(row:row)
                VStack(alignment:.leading,spacing:4) {
                    Text(model.name(row)).font(.system(size:13,weight:.semibold))
                    Text(row.subtitle).font(.system(size:11)).foregroundStyle(.secondary).monospacedDigit()
                }.frame(maxWidth:.infinity,alignment:.leading).lineLimit(1).truncationMode(.middle)
                Status(row:row,scope:model.scope).frame(width:72,alignment:.leading)
                if model.scope.isInspection {
                    metric(String(row.startText.dropFirst(5).prefix(11)),80).help(row.startText)
                    if let run = row.managed {
                        RemainingTime(run:run,updated:model.updated).font(.system(size:12))
                            .frame(width:77,alignment:.trailing).lineLimit(1)
                    } else { metric(row.idleText,77) }
                } else {
                    metric(row.running && !row.members.isEmpty ? String(format:"%.1f%%",row.cpu) : "—",57)
                    metric(row.running && !row.members.isEmpty ? memoryText(row.rss) : "—",84)
                }
            }.padding(.horizontal,13).frame(height:58).contentShape(Rectangle())
                .background(selected ? Color.sea.opacity(0.11) : .clear,in:RoundedRectangle(cornerRadius:9))
                .overlay(RoundedRectangle(cornerRadius:9).stroke(selected ? Color.sea.opacity(0.38) : .clear))
        }.buttonStyle(.plain).help(row.label)
    }

    private func metric(_ text: String, _ width: CGFloat) -> some View {
        Text(text).font(.system(size:12)).monospacedDigit().frame(width:width,alignment:.trailing).lineLimit(1)
    }

    @ViewBuilder private var selection: some View {
        if let current = model.filtered.first(where: { $0.id == model.selected }) ?? model.filtered.first {
            Detail(model:model, row:current).id(current.id)
        } else if model.scope.isInspection {
            InspectionGuide()
        } else {
            VStack { Image(systemName:"sidebar.right"); Text("无选中服务") }
                .foregroundStyle(.secondary).frame(maxWidth:.infinity,maxHeight:.infinity)
        }
    }

    @ViewBuilder private var empty: some View {
        if model.reading && model.updated == nil {
            ProgressView("正在读取本机服务…")
        } else if model.scope.isInspection && model.query.isEmpty {
            let failed = model.error != nil || model.inspectionWarning != nil
            VStack(spacing:12) {
                Image(systemName:failed ? "exclamationmark.triangle" : model.scope == .managed ? "timer" : "magnifyingglass")
                    .font(.system(size:30,weight:.regular)).foregroundStyle(failed ? Color.orange : .sea)
                Text(failed ? "本次检查未完成" : model.scope.emptyTitle).font(.headline)
                if failed { Button("重新检查") { model.refresh() } }
            }
        } else {
            VStack(spacing:10) {
                Image(systemName:"magnifyingglass").font(.title2)
                Text(model.query.isEmpty ? "此分组暂无服务" : "当前分组没有匹配结果")
                if !model.query.isEmpty { Button("清空搜索") { model.query = "" } }
            }.foregroundStyle(.secondary)
        }
    }

    private func note(_ text: String, failure: Bool = false) -> some View {
        HStack {
            Text(text).font(.callout)
            Spacer()
            if !failure { MiniButton(icon:"xmark",help:"关闭提示") { model.message = nil } }
        }.padding(10).background((failure ? Color.red : .sea).opacity(0.1),in:RoundedRectangle(cornerRadius:7))
            .padding(.horizontal,16).padding(.bottom,8)
    }

    private var footer: some View {
        HStack {
            if let stamp = model.updated {
                Text("更新于 " + stamp.formatted(date:.omitted,time:.standard)).monospacedDigit()
            }
            Spacer()
            Toggle("前台每 15 秒刷新",isOn:$model.periodic).toggleStyle(.switch).controlSize(.mini)
        }.foregroundStyle(.secondary).font(.caption).padding(.horizontal,18).frame(height:38)
    }
}
