import Foundation

extension Discovery {
    static func listener() throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        var len = socklen_t(MemoryLayout.size(ofValue: addr))
        let ready = withUnsafeMutablePointer(to: &addr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, len) == 0 && listen(fd, 1) == 0 && getsockname(fd, $0, &len) == 0
            }
        }
        expect(ready, "临时回环监听准备完毕")
        let table = try ProcessTable.capture()
        expect(table.items[getpid()]?.sockets.ports.contains(Int(UInt16(bigEndian:addr.sin_port))) == true, "读取真实监听端口")
    }
}
