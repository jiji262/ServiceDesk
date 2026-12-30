// 本机专用配置可复制到 Local/Profile.swift 后修改，构建时优先使用本机文件。
enum Profile {
    static let sitePath = "/example-web-app"
    static let siteName = "示例站点"
    static let testPrefix = "example-site-"
    static let studioPath = "/example-studio"
    static let studioModule = "example.server"
    static let roomPrefix = "example-room-"
    static let browserPrefix = "example-browser-"
    static let proxyScript = "example_proxy.py"
    static let previewPath = "/example-preview"
    static let galleryName = "示例图库"
    static let galleryModule = "example.gallery:app"
    static let entries: [String:Guide] = [:]
}
