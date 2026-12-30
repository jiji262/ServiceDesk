import SwiftUI

struct Confirm: View {
    @ObservedObject var model: Store
    let request: Request

    var body: some View {
        let row = request.row
        let action = request.action
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Symbol(row:row, size:42)
                VStack(alignment:.leading,spacing:3) {
                    Text(action.rawValue + "？").font(.title2.bold())
                    Text(model.name(row)).font(.headline)
                }
            }
            Text(row.label + (row.pid.map { "    PID \($0)" } ?? "")).font(.system(.callout,design:.monospaced))
                .textSelection(.enabled)
            if let run = row.managed {
                Text("托管 ID  " + run.id).font(.system(.callout,design:.monospaced)).textSelection(.enabled)
                Text((run.project as NSString).abbreviatingWithTildeInPath).textSelection(.enabled)
                    .font(.caption).fixedSize(horizontal:false,vertical:true)
            }
            if !row.ports.isEmpty { Text("监听端口  " + row.portText).monospacedDigit() }
            if !row.script.isEmpty {
                Text((row.script as NSString).abbreviatingWithTildeInPath).textSelection(.enabled)
                    .font(.system(.caption,design:.monospaced)).fixedSize(horizontal:false,vertical:true)
            }
            Text(action.detail).fixedSize(horizontal:false,vertical:true)
            if action != .extendRun {
                Text(row.guide.impact).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            if row.active > 0 && action != .extendRun { Text("当前有 \(row.active) 条已建立的 TCP 连接。").foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("取消") { model.request = nil }.keyboardShortcut(.cancelAction)
                Button(action.rawValue) { model.perform(request) }.buttonStyle(.borderedProminent)
                    .tint([.disable,.stop,.terminate,.finishRun].contains(action) ? .red : .sea)
            }
        }.padding(24).frame(width:408)
    }
}

struct EditName: View {
    @ObservedObject var model: Store
    let row: Service
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("自定义名称").font(.title2.bold())
            Text("仅改变本应用的显示名称，不修改系统配置。").foregroundStyle(.secondary)
            Text(row.label).font(.system(.caption,design:.monospaced))
            TextField(row.guide.name,text:$model.editValue).textFieldStyle(.roundedBorder)
            HStack {
                Button("恢复默认") { model.saveName("",row:row) }
                Spacer()
                Button("取消") { model.rename = nil }.keyboardShortcut(.cancelAction)
                Button("保存") { model.saveName(model.editValue,row:row) }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width:410).onAppear { model.editValue = model.name(row) }
    }
}
