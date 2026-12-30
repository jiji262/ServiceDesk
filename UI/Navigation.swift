import SwiftUI
import ServiceManagement

struct Navigation: View {
    @ObservedObject var model: Store
    @ViewState private var expanded = Set(["监控","开发环境","启动管理","其他"])
    var body: some View {
        VStack(spacing:8) {
            HStack {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:32,height:32)
                Text("后台服务台").font(.headline)
                Spacer()
            }.padding(.horizontal,10).padding(.top,12)
            ScrollView {
                VStack(alignment:.leading,spacing:2) {
                    entries([.overview,.all,.favorites])
                    section("监控",[.attention,.ports,.live,.review])
                    section("开发环境",[.projects,.developer,.managed,.residue] + (model.brewEnabled ? [.brew] : []) + (model.dockerEnabled ? [.containers] : []))
                    section("启动管理",[.personal,.timed,.disabled])
                    section("其他",[.third,.apple,.history])
                }
            }
            Divider()
            HStack {
                SettingsLink { Label("设置",systemImage:"gearshape") }
                Spacer()
                Button { SMAppService.openSystemSettingsLoginItems() } label: { Image(systemName:"arrow.up.right.square") }.help("登录项与扩展")
            }.buttonStyle(.plain).padding(8)
        }.padding(.horizontal,9).background(Color.surface)
    }
    private func section(_ name:String,_ scopes:[Scope]) -> some View {
        DisclosureGroup(isExpanded:Binding(get:{ expanded.contains(name) },set:{ on in
            if on { expanded.insert(name) } else { expanded.remove(name) }
        })) { entries(scopes) } label: {
            Text(name.tr).font(.caption.bold()).foregroundStyle(.secondary)
        }.padding(.top,9)
    }
    private func entries(_ scopes:[Scope]) -> some View {
        ForEach(scopes) { scope in
            let active = model.scope == scope || (scope == .residue && model.scope == .observing)
            let unavailable = model.unavailable(scope)
            let rows = model.rows.filter(scope.includes)
            let count = scope == .ports ? Set(rows.flatMap(\.ports)).count : rows.count + (scope == .attention ? model.skipped.count : 0)
            Button { model.choose(scope) } label: {
                HStack(spacing:7) {
                    Image(systemName:scope.icon).frame(width:17)
                    Text(scope.rawValue.tr).lineLimit(1)
                    Spacer(minLength:0)
                    if ![Scope.overview,.history,.brew,.containers].contains(scope) {
                        Text(unavailable ? "—" : String(count)).monospacedDigit().font(.callout)
                            .foregroundStyle(active ? Color.white : scope == .attention && count > 0 ? .orange : .secondary)
                    }
                }.padding(.horizontal,8).frame(height:29).contentShape(Rectangle())
                    .foregroundStyle(active ? Color.white : .primary)
                    .background(active ? Color(red:0.02,green:0.43,blue:0.40) : .clear,in:RoundedRectangle(cornerRadius:7))
            }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
        }
    }
}
