import SwiftUI

extension Service {
    func localHTTP(_ port: Int) -> URL? {
        let host: String
        if addresses.contains("127.0.0.1:\(port)") || addresses.contains("*:\(port)") { host = "127.0.0.1" }
        else if addresses.contains("[::1]:\(port)") { host = "[::1]" }
        else { return nil }
        return URL(string:"http://\(host):\(port)/")
    }
}

struct Listener: Identifiable {
    let row: Service
    let pid: Int32
    let port: Int
    let address: String
    let active: Int
    let uptime: String
    var id: String { "\(row.id)|\(pid)|\(address)" }
    var local: Bool { address.hasPrefix("127.") || address.hasPrefix("[::1]:") }
    var url: URL? {
        guard ["127.0.0.1:\(port)","*:\(port)","[::1]:\(port)"].contains(address) else { return nil }
        let host = address.hasPrefix("[::1]") ? "[::1]" : "127.0.0.1"
        return URL(string:"http://\(host):\(port)/")
    }
    static func all(_ rows: [Service],query:String) -> [Listener] {
        let term = query.lowercased()
        let portFilter = Int(term.hasPrefix("port:") ? String(term.dropFirst(5)) : term)
        let pidFilter = term.hasPrefix("pid:") ? Int32(term.dropFirst(4)) : nil
        var found = [Listener]()
        for row in rows {
            let members = row.kind == .developer && row.managed == nil ? row.members.prefix(1) : row.members[...]
            for p in members {
                if let pidFilter, pidFilter != p.pid { continue }
                for address in p.sockets.addresses {
                    guard let value = address.split(separator:":").last, let port = Int(value), row.ports.contains(port) else { continue }
                    if let portFilter, portFilter != port && (term.hasPrefix("port:") || portFilter != p.pid) { continue }
                    found.append(Listener(row:row,pid:p.pid,port:port,address:address,active:p.sockets.active,uptime:p.uptime))
                }
            }
        }
        return found
    }
}

struct PortTable: View {
    @ObservedObject var model: Store
    var body: some View {
        let listeners = model.listeners
        Table(listeners,selection:$model.listenerID,sortOrder:$model.portOrder) {
            TableColumn("端口",value:\.port) { Text(String($0.port)) }.width(54)
            TableColumn("服务",value:\.row.displayName) { item in
                VStack(alignment:.leading) { Text(item.row.displayName); Text(item.row.projectName).font(.caption).foregroundStyle(.secondary) }.lineLimit(1).padding(.vertical,4)
            }.width(min:105,ideal:160)
            TableColumn("PID",value:\.pid) { Text(String($0.pid)) }.width(56)
            TableColumn("地址",value:\.address) { item in
                VStack(alignment:.leading) { Text(item.address); Text(item.local ? "仅本机".tr : "非回环".tr).font(.caption).foregroundStyle(item.local ? Color.secondary : .orange) }
            }.width(min:110,ideal:142)
            TableColumn("进程连接",value:\.active) { Text(String($0.active)) }.width(64)
            TableColumn("运行时长",value:\.uptime).width(85)
        }.contextMenu(forSelectionType:String.self) { ids in
                if let item = listeners.first(where:{ ids.contains($0.id) }) {
                    Button("复制端口") { copy(String(item.port)) }
                    Button("复制地址") { copy(item.address) }
                    if model.error == nil, model.rule(item.row).httpPorts.contains(item.port), let url = item.url {
                        Button("打开网页") { NSWorkspace.shared.open(url) }
                    }
                    Button("详情") { model.reveal(item.row) }
                }
            }.overlay { if listeners.isEmpty { EmptyResults(model:model) } }
    }
    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text,forType:.string)
        model.show("已复制".tr)
    }
}
