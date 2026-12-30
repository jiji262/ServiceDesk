import SwiftUI
import UserNotifications
import UniformTypeIdentifiers

struct DeskSettings: View {
    @ObservedObject var model: Store
    @AppStorage("compact") private var compact = false
    @ViewState private var notice = ""
    @ViewState private var pending: Preferences?
    @ViewState private var language = Bundle.main.preferredLocalizations.first == "en" ? "en" : "zh-Hans"
    var body: some View {
        Form {
            Section("监控") {
                Picker("采样",selection:$model.mode) { ForEach(Sampling.allCases,id:\.self) { Text($0.rawValue.tr) } }
                Text("每 15 秒采样。关闭窗口后需同时开启菜单栏和后台观察。").font(.caption)
                Toggle("显示菜单栏图标",isOn:$model.menubar)
                Toggle("异常、新增启动项和到期提醒",isOn:Binding(get:{ model.notify },set:{ enabled in
                    if !enabled { model.notify = false; return }
                    Task {
                        do {
                            model.notify = try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])
                            if !model.notify { notice = "请在系统设置中允许通知".tr }
                        } catch { notice = error.localizedDescription }
                    }
                }))
                Stepper("CPU ≥ \(model.preferences.cpu)%",value:$model.preferences.cpu,in:1...10000,step:5)
                Stepper("RSS ≥ \(model.preferences.memory) MiB",value:$model.preferences.memory,in:1...1000000,step:128)
            }
            Section("外部工具 · 仅读取") {
                Toggle("Homebrew Services",isOn:$model.brewEnabled)
                Toggle("Docker",isOn:$model.dockerEnabled)
            }
            Section("界面") {
                Toggle("紧凑行高",isOn:$compact)
                Picker("语言（重启生效）",selection:$language) {
                    Text("简体中文").tag("zh-Hans")
                    Text("English").tag("en")
                }.onChange(of:language) { _,value in UserDefaults.standard.set([value],forKey:"AppleLanguages") }
            }
            Section("本机配置") {
                Text("导出说明、项目、收藏、依赖和阈值，包含本机路径。不会导出系统配置或日志。").font(.caption)
                HStack {
                    Button("导出 JSON") { exportRules() }
                    Button("导入 JSON") { loadRules() }
                }.confirmationDialog("覆盖当前本机配置？",isPresented:Binding(get:{ pending != nil },set:{ if !$0 { pending = nil } })) {
                    Button("覆盖",role:.destructive) { if let pending { model.preferences = pending; notice = "已导入".tr } }
                }
                if !notice.isEmpty { Text(notice).textSelection(.enabled) }
            }
        }.formStyle(.grouped).frame(width:490,height:620)
    }
    private func exportRules() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "ServiceDesk.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try JSONEncoder().encode(model.preferences).write(to:url,options:.atomic); notice = "已导出".tr }
        catch { notice = error.localizedDescription }
    }
    private func loadRules() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let handle = try FileHandle(forReadingFrom:url)
            defer { try? handle.close() }
            pending = try Preferences.decode(handle.read(upToCount:2000001) ?? Data())
        } catch { notice = error.localizedDescription }
    }
}

struct InspectionWarning: View {
    @ObservedObject var model: Store
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Label(model.inspectionWarning ?? "",systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
            if !FileManager.default.isExecutableFile(atPath:Launcher.source) {
                Text("在源码仓库根目录运行安装命令，完成后刷新。")
                Button("复制安装命令") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("./Tools/with-test-service/install.sh",forType:.string)
                    model.show("已复制".tr)
                }
            }
        }
    }
}
