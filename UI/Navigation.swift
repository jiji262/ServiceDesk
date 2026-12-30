import SwiftUI
import ServiceManagement

struct Navigation: View {
    @ObservedObject var model: Store

    var body: some View {
        VStack(alignment:.leading, spacing:4) {
            HStack(spacing:9) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:38,height:38)
                VStack(alignment:.leading,spacing:1) {
                    Text("后台服务台").font(.system(size:16,weight:.bold))
                    Text("这台 Mac").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.horizontal,8).padding(.vertical,18)
            group("查看", [.all,.live,.review,.residue,.disabled])
            group("来源与类型", [.personal,.timed,.developer,.third,.apple])
            Spacer(minLength:12)
            Divider()
            Button { SMAppService.openSystemSettingsLoginItems() } label: {
                HStack {
                    Image(systemName:"gearshape")
                    Text("登录项与扩展")
                    Spacer()
                    Image(systemName:"arrow.up.right").font(.caption)
                }.contentShape(Rectangle()).padding(9)
            }.buttonStyle(.plain).foregroundStyle(.secondary)
        }.padding(.horizontal,12).padding(.bottom,10)
            .frame(width:194).background(Color.surface)
    }

    @ViewBuilder private func group(_ heading: String, _ scopes: [Scope]) -> some View {
        Text(heading).font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary)
            .padding(.leading,10).padding(.bottom,2).padding(.top,12)
        ForEach(scopes) { item in
            let active = model.scope == item || (item == .residue && model.scope.isInspection)
            let count = model.rows.filter(item.includes).count
            Button { model.choose(item) } label: {
                HStack(spacing:9) {
                    Image(systemName:item.icon).frame(width:18).foregroundStyle(active ? Color.white : Color.secondary)
                    Text(item.rawValue).fontWeight(active ? .semibold : .regular)
                    Spacer()
                    Text("\(count)").font(.callout.monospacedDigit())
                        .foregroundStyle(active ? Color.white : item == .residue && count > 0 ? .orange : .secondary)
                }.foregroundStyle(active ? Color.white : .primary)
                    .padding(.horizontal,10).frame(height:34)
                    .background(active ? Color(red:0.02,green:0.43,blue:0.40) : .clear,
                                in:RoundedRectangle(cornerRadius:8))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }
}
