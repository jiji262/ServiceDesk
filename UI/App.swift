import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !UserDefaults.standard.bool(forKey:"menu2")
    }
}

@main struct ServiceDeskApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = Store()

    var body: some Scene {
        Window("后台服务台",id:"desk") {
            Board(model:model).onAppear { model.start() }
        }.defaultSize(width:1280,height:800)
        Settings { DeskSettings(model:model) }
        MenuBarExtra("后台服务台",systemImage:"server.rack",isInserted:Binding(
            get: { model.menubar },
            set: { if model.menubar != $0 { model.menubar = $0 } }
        )) {
            DeskMenu(model:model)
        }
    }
}

private struct DeskMenu: View {
    @ObservedObject var model: Store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            Button("打开后台服务台") { open(.overview) }
            ForEach([Scope.attention,.managed]) { scope in
                let count = model.rows.filter(scope.includes).count + (scope == .attention ? model.skipped.count : 0)
                Button(scope.rawValue.tr + " · " + (model.unavailable(scope) ? "—" : String(count))) { open(scope) }
            }
            Divider()
            Button("刷新") { model.refresh(force:true) }
            SettingsLink { Text("设置") }
            Button("退出") { NSApp.terminate(nil) }
        }
    }
    private func open(_ scope: Scope) {
        model.query = ""
        model.choose(scope)
        openWindow(id:"desk")
        NSApp.activate(ignoringOtherApps:true)
    }
}
