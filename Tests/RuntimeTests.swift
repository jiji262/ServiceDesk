import Foundation
extension Discovery {
    static func runtime() {
        let sockets = TCP.parse("""
        p4400
        f21
        n127.0.0.1:8090
        TST=LISTEN
        f22
        n[::1]:8090
        TST=LISTEN
        f23
        n127.0.0.1:8090->127.0.0.1:54022
        TST=ESTABLISHED
        """)
        expect(sockets[4400]?.ports == [8090] && sockets[4400]?.active == 1, "解析多协议套接字及活跃连接")
        let info = Registration.parse(ResultText(code:0, text:"gui/501/test = {\n\tpath = /tmp/test\n\tstate = running\n\tpid = 400\n\t\tstate = active\n}"))
        expect(info.pid == 400 && info.path == "/tmp/test", "解析运行实例和注册路径")
        expect(Registration.parse(ResultText(code:113, text:"")).loaded == false, "区分未注册与命令错误")
        expect(Registration.parse(ResultText(code:1, text:"")).loaded == nil, "无读取权限时保留未知状态")
        expect(Registration.parse(ResultText(code:0, text:"?")).loaded == nil, "解析失败时禁止猜测")
    }
}
