import AppKit
// PRSS 圖示（2026-12-01 重新設計）：墨色底，白色方頭 P，P 的肚子是 RSS 訊號弧，中心一顆紅點（訊號源，也是今天的重點）。
// 全平面：不畫陰影、不用漸層。macOS 26 起系統讀 AppIcon.icon，裡面把 glass、specular、shadow、translucency 全關，
// 否則系統會替舊式 appiconset 自動加玻璃反光與發光陰影。舊式 appiconset 只留給更舊的系統。
// 用法：swift Tools/make-icon.swift <root>              → 寫入 Mac/Resources/AppIcon.icon 和 Assets.xcassets/AppIcon.appiconset
//       swift Tools/make-icon.swift preview <out.png>    → 512／64／32／16 並排看
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: 1) }
let red = rgb(0.89, 0.31, 0.23)          // Paper.red
let ink = rgb(0.11, 0.11, 0.12)
let white = rgb(1, 1, 1)

// P，畫在 1024 的圖示畫布上（整張就是圖示主體，系統自己裁圓角）
func mark(_ c: CGContext) {
    let w: CGFloat = 132, R: CGFloat = 262, h: CGFloat = 700
    let x = (1024 - w - R) / 2 + 8, top = (1024 - h) / 2
    let center = CGPoint(x: x + w, y: top + R)
    func half(_ r0: CGFloat, _ r1: CGFloat, _ color: CGColor) {
        let p = CGMutablePath()
        p.addArc(center: center, radius: r1, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
        if r0 > 0 { p.addArc(center: center, radius: r0, startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: true) }
        p.closeSubpath(); c.setFillColor(color); c.addPath(p); c.fillPath()
    }
    half(0, 92, red)
    half(170, R, white)
    c.setFillColor(white); c.fill(CGRect(x: x, y: top, width: w + 2, height: h))   // +2 蓋住直筆和弧的接縫
}

// 舊式圖示：824 主體、圓角 185，平的，不加陰影
func legacy(_ s: CGFloat) -> NSImage {
    NSImage(size: NSSize(width: s, height: s), flipped: true) { _ in
        let c = NSGraphicsContext.current!.cgContext
        c.scaleBy(x: s / 1024, y: s / 1024)
        c.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)); c.clip()
        c.translateBy(x: 100, y: 100); c.scaleBy(x: 824 / 1024, y: 824 / 1024)
        c.setFillColor(ink); c.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
        mark(c)
        return true
    }
}

func png(_ img: NSImage, _ px: Int, _ py: Int? = nil) -> Data {
    let py = py ?? px
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: py, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: px, height: py)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    img.draw(in: NSRect(x: 0, y: 0, width: px, height: py)); NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let args = CommandLine.arguments
if args[1] == "preview" {
    let sheet = NSImage(size: NSSize(width: 760, height: 560), flipped: true) { _ in
        NSColor(white: 0.88, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 760, height: 560).fill()
        legacy(512).draw(in: NSRect(x: 20, y: 20, width: 512, height: 512))
        legacy(64).draw(in: NSRect(x: 560, y: 40, width: 64, height: 64))
        legacy(32).draw(in: NSRect(x: 650, y: 56, width: 32, height: 32))
        legacy(16).draw(in: NSRect(x: 705, y: 64, width: 16, height: 16))
        return true
    }
    try! png(sheet, 760, 560).write(to: URL(fileURLWithPath: args[2]))
} else {
    let icon = args[1] + "/Mac/Resources/AppIcon.icon/"
    try? FileManager.default.removeItem(atPath: icon)
    try! FileManager.default.createDirectory(atPath: icon + "Assets", withIntermediateDirectories: true)
    let layer = NSImage(size: NSSize(width: 1024, height: 1024), flipped: true) { _ in mark(NSGraphicsContext.current!.cgContext); return true }
    try! png(layer, 1024).write(to: URL(fileURLWithPath: icon + "Assets/p.png"))
    try! """
    {
      "fill" : { "solid" : "srgb:0.11000,0.11000,0.12000,1.00000" },
      "groups" : [
        {
          "layers" : [ { "glass" : false, "image-name" : "p.png", "name" : "p" } ],
          "lighting" : "combined",
          "shadow" : { "kind" : "none", "opacity" : 0 },
          "specular" : false,
          "translucency" : { "enabled" : false, "value" : 0 }
        }
      ],
      "supported-platforms" : { "squares" : [ "macOS" ] }
    }
    """.write(toFile: icon + "icon.json", atomically: true, encoding: .utf8)
    let dir = args[1] + "/Mac/Resources/Assets.xcassets/AppIcon.appiconset/"
    for size in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            try! png(legacy(CGFloat(size * scale)), size * scale).write(to: URL(fileURLWithPath: dir + "Icon-MacOS-\(size)x\(size)@\(scale)x.png"))
        }
    }
}
