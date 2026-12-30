import AppKit

func image(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:pixels, pixelsHigh:pixels,
        bitsPerSample:8, samplesPerPixel:4, hasAlpha:true, isPlanar:false, colorSpaceName:.deviceRGB,
        bytesPerRow:0, bitsPerPixel:0)!
    let context = NSGraphicsContext(bitmapImageRep:rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let scale = CGFloat(pixels)/1024
    context.cgContext.scaleBy(x:scale,y:scale)
    let tile = NSBezierPath(roundedRect:NSRect(x:88,y:88,width:848,height:848),xRadius:196,yRadius:196)
    let top = NSColor(red:0.04,green:0.62,blue:0.56,alpha:1)
    let base = NSColor(red:0.025,green:0.22,blue:0.28,alpha:1)
    NSGradient(starting:top,ending:base)!.draw(in:tile,angle:-60)
    for (index, y) in [650,448,246].enumerated() {
        let bar = NSRect(x:220,y:y,width:584,height:136)
        let pill = NSBezierPath(roundedRect:bar,xRadius:68,yRadius:68)
        NSColor.white.withAlphaComponent(index == 1 ? 0.25 : 0.94).setFill()
        pill.fill()
        let x = index == 1 ? 248 : 696
        (index == 1 ? NSColor(red:0.58,green:1,blue:0.82,alpha:1) : base).setFill()
        NSBezierPath(ovalIn:NSRect(x:x,y:y+28,width:80,height:80)).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using:.png,properties:[:])!
}

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
for n in [16,32,128,256,512] {
    for density in [1,2] {
        let name = "icon_\(n)x\(n)" + (density == 2 ? "@2x" : "") + ".png"
        try image(n*density).write(to:dir.appendingPathComponent(name))
    }
}
