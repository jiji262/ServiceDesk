import Foundation

struct Guide: Equatable {
    let name: String
    let purpose: String
    let impact: String
    var icon = "gearshape.2"
    var optional = false
    var protected = false
}

enum Catalog {
    static let entries: [String: Guide] = [
        "com.yepanywhere.server": Guide(name: "Yep Anywhere", purpose: "从其他设备访问 Claude Code 会话。",
            impact: "会中断远程会话管理。不需要此功能时可以保持停用。", icon: "iphone.and.arrow.forward", optional: true),
        "com.tencent.LemonDaemon": Guide(name: "腾讯 Lemon 守护进程", purpose: "系统清理和维护服务。",
            impact: "不用清理功能时，可在 Lemon 设置中关闭。", icon: "leaf", optional: true),
        "com.tencent.LemonMonitor": Guide(name: "腾讯 Lemon 监控", purpose: "菜单栏状态及清理提醒。",
            impact: "关闭可能影响监测和提醒。", icon: "gauge.with.dots.needle.50percent", optional: true),
        "com.tencent.Lemon.trash": Guide(name: "Lemon 废纸篓监听", purpose: "废纸篓发生变化时唤醒清理助手。",
            impact: "不再由这项任务触发清理提示。", icon: "trash", optional: true),
        "com.tencent.Lemon.uninstall": Guide(name: "Lemon 卸载助手", purpose: "按需提供卸载辅助功能。",
            impact: "建议通过原应用管理。", icon: "trash"),
        "com.netease.uuremote.daemon": remote, "com.netease.uuremote.agent": remote,
        "com.docker.socket": docker, "com.docker.vmnetd": docker,
        "com.microsoft.office.licensingV2.helper": Guide(name: "Office 授权", purpose: "Office 许可管理。",
            impact: "关闭可能影响应用激活。", icon: "key")
    ]

    private static let remote = Guide(name: "UU 远程", purpose: "远程桌面和无人值守连接。",
        impact: "会影响远程访问。请在确认不需要远控后用原应用管理。", icon: "desktopcomputer")
    private static let docker = Guide(name: "Docker 助手", purpose: "容器网络或本地套接字支持。",
        impact: "会影响容器运行，建议在 Docker 内管理。", icon: "shippingbox")

    static func lookup(_ label: String, entry: String) -> Guide {
        if let guide = Profile.entries[label] ?? entries[label] { return guide }
        let vendors = ["com.citrolabs.":"Ego", "com.google.":"Google", "us.zoom.":"Zoom", "com.microsoft.":"Microsoft"]
        if let vendor = vendors.first(where: { label.hasPrefix($0.key) }),
           label.lowercased().contains("update") || label == "us.zoom.ZoomDaemon" {
            return Guide(name: vendor.value + " 更新助手".tr, purpose: "检查或安装应用更新。",
                         impact: "停用可能影响自动更新。", icon: "arrow.down.circle")
        }
        let name = entry.isEmpty ? label : URL(fileURLWithPath: entry).lastPathComponent
        return Guide(name: name, purpose: "根据本机启动配置发现，请核对标识和入口文件。",
                     impact: "用途尚未确认。先确认所属应用和依赖，再决定是否停用。")
    }
}
