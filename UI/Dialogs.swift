import SwiftUI

struct Confirm: View {
    @ObservedObject var model: Store
    let request: Request
    var body: some View {
        let row = request.row
        let action = request.action
        VStack(alignment:.leading,spacing:14) {
            Text(request.title + "?").font(.title2.bold())
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    Text(model.name(row)).font(.headline)
                    Text(row.label + (row.pid.map { "    PID \($0)" } ?? "")).font(.system(.callout,design:.monospaced)).textSelection(.enabled)
                    if let run = row.managed {
                        Text("托管 ID".tr + "  " + run.id).textSelection(.enabled)
                        Text((run.project as NSString).abbreviatingWithTildeInPath).textSelection(.enabled)
                    }
                    if !row.ports.isEmpty { Text("监听端口".tr + "  " + row.portText).monospacedDigit() }
                    if !row.script.isEmpty { Text((row.script as NSString).abbreviatingWithTildeInPath).textSelection(.enabled).font(.caption.monospaced()) }
                    if let next = request.next {
                        Text("1. " + action.detail.tr)
                        Text("2. " + next.detail.tr)
                        Text("第二步失败不会撤销第一步。".tr).foregroundStyle(.orange)
                    } else { Text(action.detail.tr) }
                    if row.important { Label("重要服务",systemImage:"exclamationmark.triangle").foregroundStyle(.orange) }
                    Text(row.guide.impact.tr).foregroundStyle(.secondary)
                    if !model.rule(row).impact.isEmpty { Text(model.rule(row).impact) }
                    let dependents = model.rows.filter { model.rule($0).dependencies.contains(row.annotationKey) }
                    if !dependents.isEmpty { Text("依赖此服务".tr + ": " + dependents.map(\.displayName).joined(separator:", ")).foregroundStyle(.orange) }
                    if row.active > 0 { Text("TCP 连接".tr + ": \(row.active)").foregroundStyle(.orange) }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.frame(height:320)
            HStack {
                Spacer()
                Button("取消") { model.request = nil }.keyboardShortcut(.cancelAction)
                Button(request.title) { model.perform(request) }.buttonStyle(.borderedProminent)
                    .tint([.disable,.stop,.terminate,.finishRun].contains(action) ? .red : .sea)
            }
        }.padding(24).frame(width:460)
    }
}

struct EditName: View {
    @ObservedObject var model: Store
    let row: Service
    @ViewState private var draft = Annotation()
    @ViewState private var ports = ""
    @ViewState private var error = ""
    var body: some View {
        VStack(alignment:.leading) {
            Text("编辑服务信息").font(.title2.bold())
            Text(row.label).textSelection(.enabled)
            Text("仅修改本机说明，不改变系统配置和管理权限。同一入口的实例共享设置。").font(.callout).foregroundStyle(.secondary)
            Form {
                TextField("名称",text:$draft.name,prompt:Text(row.guide.name.tr))
                TextField("所属项目",text:$draft.project,prompt:Text(row.projectRoot))
                TextField("分类",text:$draft.category)
                TextField("用途",text:$draft.purpose,axis:.vertical).lineLimit(2...4)
                TextField("停用影响",text:$draft.impact,axis:.vertical).lineLimit(2...4)
                Picker("图标",selection:$draft.icon) {
                    Text("默认").tag("")
                    ForEach(["globe","terminal","server.rack","cylinder","folder","clock","network"],id:\.self) { Image(systemName:$0).tag($0) }
                }
                TextField("已确认的 HTTP 端口",text:$ports,prompt:Text("5173,8080"))
                Toggle("收藏",isOn:$draft.favorite)
                Toggle("重要服务",isOn:$draft.important)
                DisclosureGroup("依赖服务") {
                    ForEach(model.rows.filter { $0.annotationKey != row.annotationKey }) { item in
                        Toggle(item.displayName + " · " + item.label,isOn:Binding(get:{ draft.dependencies.contains(item.annotationKey) },set:{ on in
                            draft.dependencies.removeAll { $0 == item.annotationKey }
                            if on { draft.dependencies.append(item.annotationKey) }
                        }))
                    }
                }
            }.formStyle(.grouped)
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
            HStack {
                Button("恢复默认") { draft = Annotation(); ports = "" }
                Spacer()
                Button("取消") { model.rename = nil }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    let terms = ports.split(separator:",").map { $0.trimmingCharacters(in:.whitespaces) }
                    let numbers = terms.compactMap(Int.init)
                    guard numbers.count == terms.count, numbers.allSatisfy({ (1...65535).contains($0) }), draft.dependencies.count <= 100,
                          [draft.name,draft.purpose,draft.impact,draft.project,draft.category].allSatisfy({ $0.count <= 500 }) else { error = "请检查端口、依赖数量和字段长度".tr; return }
                    draft.httpPorts = numbers
                    model.save(draft,for:row)
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width:510,height:590).onAppear {
            draft = model.rule(row)
            ports = draft.httpPorts.map(String.init).joined(separator:",")
        }
    }
}
