import Foundation

enum Extras {
    static let known: [String:Guide] = [
        "mihomo": Guide(name:"Sparkle 代理内核", purpose:"提供本机网络代理，供系统与应用连接。",
                        impact:"直接停止可能导致无法联网。请通过代理应用管理。", icon:"network", protected:true),
        "cloudflared": Guide(name:"Cloudflare 隧道", purpose:"连接本地服务与远程访问通道，请在路径中确认所属应用。",
                             impact:"停止会中断远程连接。请通过所属应用管理。", icon:"cloud"),
        "caffeinate": Guide(name:"防止系统休眠", purpose:"为长时间运行的任务保持电脑唤醒。",
                            impact:"请在所属应用中调整防休眠设置。", icon:"cup.and.saucer"),
        "Maccy": Guide(name:"Maccy 剪贴板", purpose:"记录和检索复制历史。",
                       impact:"退出后不再记录复制内容，可在系统设置中管理登录项。", icon:"clipboard", optional:true),
        "adb": Guide(name:"Android 调试服务", purpose:"与手机、电视和模拟器通信。",
                     impact:"停用会中断设备调试，建议通过 Android 开发工具管理。", icon:"tv", optional:true),
        "SkydiveHelper": Guide(name:"OpenAI 桌面操作助手", purpose:"支持应用自动化操作。",
                               impact:"关闭可能影响电脑操作任务。", icon:"cursorarrow"),
        "WindowServer": system("窗口合成", "管理桌面窗口、显示和图形合成。"),
        "mds": system("聚焦索引", "维护聚焦搜索的元数据。"),
        "powerd": system("系统电源管理", "负责休眠和电源策略。"),
        "ControlCenter": system("控制中心", "系统快捷控制和隔空播放等服务。"),
        "rapportd": system("连续互通", "发现和连接附近 Apple 设备。"),
        "coreaudiod": system("系统音频", "管理音频驱动和输入输出。"),
        "mDNSResponder": system("域名解析", "解析域名及发现局域网服务。"),
        "airportd": system("无线局域网", "管理 Wi-Fi 连接。"),
        "bluetoothd": system("蓝牙", "管理蓝牙设备与连接。"),
        "backupd": system("时间机器", "管理本地和外部备份。")
    ]

    private static func system(_ name: String, _ purpose: String) -> Guide {
        Guide(name:name, purpose:purpose, impact:"由 macOS 管理，建议保留。", icon:"apple.logo", protected:true)
    }

    static func listener(_ p: ProcessRow, table: ProcessTable) -> Service {
        let cwd = p.cwd
        let args = p.arguments()
        let script = Job.entry(args, root: cwd)
        let key = URL(fileURLWithPath: script.isEmpty ? cwd : script).lastPathComponent
        let group = classify(args, cwd: cwd, binary: p.binary)
        let info = group?.0 ?? Guide(name: key.isEmpty ? p.binary : key, purpose: "发现正在监听 TCP 端口的进程，请核对程序及工作目录。",
                                     impact: "无法确认用途，请通过所属程序管理。", icon:"terminal")
        var row = Service(id:"port-\(p.pid)-\(p.birth ?? 0)", kind:.developer, guide:info, members:table.family(p.pid),
                       entry:script, directory:cwd, temporary:group?.1 == true, networkKnown:table.networkAvailable)
        row.parentName = table.items[p.parent]?.binary
        if group?.1 == true, let python = args.first, python.hasSuffix(Profile.sitePath + "/.venv/bin/python") {
            row.project = String(python.dropLast("/.venv/bin/python".count))
        } else {
            row.project = cwd
        }
        return row
    }

    static func classify(_ args: [String], cwd: String, binary: String) -> (Guide,Bool)? {
        let python = binary.hasPrefix("python") || binary == "Python"
        if binary == "T3 Code (Beta)" { return (web("T3 本地服务", "会话管理与自动化工具的本机接口。"), false) }
        if binary == "QQEXDOC" { return (web("腾讯文档", "QQ 内的文档预览与编辑。"),false) }
        if python && cwd.hasSuffix(Profile.previewPath) && args.contains("serve.py") {
            return (web(Profile.galleryName + " 设计预览".tr, "为网页验证提供本机设计预览。"),false)
        }
        if python, let test = fixture(args, cwd: cwd) { return (test,true) }
        if python && args.contains(Profile.studioModule) { return (web("工作室主服务", "为工作室提供本地编辑和预览接口。"),false) }
        if python && args.contains(Profile.galleryModule) { return (web(Profile.galleryName + " 图库".tr, "提供本机图库浏览。"),false) }
        if cwd.hasSuffix(Profile.sitePath) && args.contains("app.main:app") {
            return (web(Profile.siteName + " 主站".tr, "提供本机创作工具，请与临时测试实例区分。"),false)
        }
        if python && args.contains(where: { ($0 as NSString).lastPathComponent == Profile.proxyScript }) {
            return (web("工作室预览代理", "转发设计稿与工作室主服务之间的请求。"),false)
        }
        if args.contains(where: { $0.hasSuffix("/claude-design/scripts/server.mjs") }) {
            return (web("设计稿预览", "提供本机设计稿预览。请核对工作目录。"),false)
        }
        return nil
    }

    static func canonical(_ path: String) -> String {
        let dir = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
        return dir.hasPrefix("/private/var/") ? String(dir.dropFirst("/private".count)) : dir
    }

    private static func fixture(_ args: [String], cwd: String) -> Guide? {
        let tmp = canonical(FileManager.default.temporaryDirectory.path) + "/"
        if canonical(cwd).hasPrefix(tmp + Profile.testPrefix), siteTest(args) {
            return testGuide(Profile.siteName + " 临时验证".tr, "该服务使用独立的临时测试目录。")
        }
        guard cwd.hasSuffix(Profile.studioPath), args.count == 8,
              Array(args.prefix(4)) == [".venv/bin/python","-B","-m",Profile.studioModule] else { return nil }
        let rest = Array(args.suffix(4))
        let room = rest[2] == "--studio" && rest[0...1] == ["--port","0"]
        let browser = rest[0] == "--studio" && rest[2...3] == ["--port","0"]
        let validRoom = room && canonical(rest[3]).hasPrefix(tmp + Profile.roomPrefix)
        let validBrowser = browser && canonical(rest[1]).hasPrefix(tmp + Profile.browserPrefix) && rest[1].hasSuffix("/studio")
        guard validRoom || validBrowser else { return nil }
        return testGuide("工作室临时验证", "该服务使用测试创建的临时工作室。")
    }

    private static func siteTest(_ args: [String]) -> Bool {
        guard args.count == 8, args[0].hasSuffix(Profile.sitePath + "/.venv/bin/python"),
              args[1...3] == ["-W","ignore","-B"] else { return false }
        return ["srv.py","srv-slow.py"].contains(args[4]) && ["rv4","repo","verify"].contains(args[5])
            && UInt16(args[6]) != nil && ["solo","studio","duo","empty"].contains(args[7])
    }

    private static func web(_ name: String, _ purpose: String) -> Guide {
        Guide(name:name, purpose:purpose, impact:"退出会中断使用该地址的页面，请从启动它的项目中管理。", icon:"globe")
    }

    private static func testGuide(_ name: String, _ purpose: String) -> Guide {
        Guide(name:name, purpose:purpose, impact:"仅在测试已结束时停止。停止后需要重新运行测试才能恢复。", icon:"testtube.2", optional:true)
    }
}
