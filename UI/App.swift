import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct ServiceDeskApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = Store()

    var body: some Scene {
        Window("后台服务台", id:"desk") {
            Board(model:model)
        }.defaultSize(width:1200,height:758)
    }
}
