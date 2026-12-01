import AppKit
// NetNewsWire（自編版）圖示：從報紙版面長出來——灰底、白卡、紅橘粉漸層線（今日重點的頂線）、主圖大卡＋側欄小卡。
//   a  縮小的頭版（2026-11-20 用到 11-30）：紅色星期＋墨色日期、漸層線、左邊主圖卡（白色標題條）、右邊兩張小卡
//   b  漸層滿版底，正中一張白色頭版卡
//   c  白底，一張大主圖卡（漸層圖面＋白標題條），上方漸層線
//   d  簡約：白底，一條粗漸層線（今日重點的頂線）＋一條墨色標題（定案，2026-11-30，她嫌 a 不夠簡約）
//   e  簡約：白底，紅色小字條（星期）＋墨色粗體 P，下面漸層線
//   f  簡約：漸層滿版底，三條白線（一頁報紙的標題與內文）
// 用法：swift tools/make-icon.swift <a|b|c> <root>   → 寫入 Mac/Resources/Assets.xcassets/AppIcon.appiconset
//       swift tools/make-icon.swift preview <out.png> [款式…]  → 並排（預設 a b c）
//       swift tools/make-icon.swift icon <root>   → 寫入 Mac/Resources/AppIcon.icon（d 款，macOS 26 起用這份）
//         舊式 appiconset 在 macOS 26 起會被系統自動加玻璃反光與陰影；.icon 能把 glass、specular、shadow 全關，圖示才是平的
// macOS 圖示格線：1024 畫布、824 主體、圓角 185
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: 1) }
let red = rgb(0.89, 0.31, 0.23)          // Paper.red
let orange = rgb(1.0, 0.58, 0.0)         // SwiftUI .orange
let pink = rgb(1.0, 0.18, 0.33)          // SwiftUI .pink
let canvas = rgb(0.957, 0.957, 0.965)    // Paper.canvas（淺色）
let white = rgb(1, 1, 1)
let ink = rgb(0.11, 0.11, 0.12)
let faint = rgb(0.80, 0.80, 0.82)

func draw(_ v: String, _ s: CGFloat) -> NSImage {
    NSImage(size: NSSize(width: s, height: s), flipped: true) { _ in
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x: s / 1024, y: s / 1024)
        let body = CGRect(x: 100, y: 100, width: 824, height: 824)
        let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
        func gradient(_ r: CGRect, _ colors: [CGColor], vertical: Bool = false) {
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: nil)!
            ctx.saveGState(); ctx.clip(to: r)
            ctx.drawLinearGradient(g, start: CGPoint(x: r.minX, y: vertical ? r.minY : r.midY), end: CGPoint(x: vertical ? r.minX : r.maxX, y: vertical ? r.maxY : r.midY), options: [])
            ctx.restoreGState()
        }
        func rr(_ r: CGRect, _ radius: CGFloat, _ c: CGColor) {
            ctx.setFillColor(c); ctx.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)); ctx.fillPath()
        }
        func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: CGColor) { rr(CGRect(x: x, y: y, width: w, height: h), h / 2, c) }
        func card(_ r: CGRect, _ radius: CGFloat, shadow: CGFloat = 1) {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 8 * shadow * s / 1024), blur: 22 * shadow * s / 1024, color: NSColor.black.withAlphaComponent(0.16).cgColor)
            rr(r, radius, white); ctx.restoreGState()
        }
        func picture(_ r: CGRect, _ radius: CGFloat) {
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)); ctx.clip()
            gradient(r, [red, orange, pink])
            gradient(CGRect(x: r.minX, y: r.midY, width: r.width, height: r.height / 2), [CGColor(red: 0.5, green: 0.06, blue: 0.14, alpha: 0), CGColor(red: 0.5, green: 0.06, blue: 0.14, alpha: 0.5)], vertical: true)
            ctx.restoreGState()
        }
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 10 * s / 1024), blur: 24 * s / 1024, color: NSColor.black.withAlphaComponent(0.28).cgColor)
        ctx.addPath(shape); ctx.setFillColor(["c", "d", "e"].contains(v) ? white : canvas); ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(shape); ctx.clip()
        switch v {
        case "a":
            bar(196, 208, 92, 26, red)
            bar(196, 252, 250, 58, ink)
            bar(196, 346, 632, 12, pink); gradient(CGRect(x: 196, y: 346, width: 632, height: 12), [red, orange, pink])
            let hero = CGRect(x: 196, y: 400, width: 392, height: 404)
            ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: 8 * s / 1024), blur: 22 * s / 1024, color: NSColor.black.withAlphaComponent(0.16).cgColor)
            rr(hero, 40, white); ctx.restoreGState()
            picture(hero, 40)
            bar(232, 680, 300, 30, white); bar(232, 728, 200, 30, white.copy(alpha: 0.85)!)
            for y: CGFloat in [400, 612] {
                let r = CGRect(x: 616, y: y, width: 212, height: 192)
                card(r, 32)
                ctx.saveGState(); ctx.addPath(CGPath(roundedRect: r, cornerWidth: 32, cornerHeight: 32, transform: nil)); ctx.clip()
                gradient(CGRect(x: r.minX, y: r.minY, width: r.width, height: 92), y == 400 ? [orange, pink] : [pink, red])
                ctx.restoreGState()
                bar(r.minX + 24, r.minY + 116, 150, 22, ink); bar(r.minX + 24, r.minY + 152, 100, 18, faint)
            }
        case "b":
            gradient(body, [orange, red, pink], vertical: true)
            let paper = CGRect(x: 232, y: 228, width: 560, height: 568)
            ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: 18 * s / 1024), blur: 40 * s / 1024, color: NSColor.black.withAlphaComponent(0.30).cgColor)
            rr(paper, 56, white); ctx.restoreGState()
            bar(280, 280, 70, 22, red)
            bar(280, 316, 200, 48, ink)
            picture(CGRect(x: 280, y: 400, width: 464, height: 250), 30)
            bar(280, 680, 330, 28, ink); bar(280, 726, 220, 24, faint)
        case "d":
            let line = CGRect(x: 220, y: 380, width: 584, height: 96)
            ctx.saveGState(); ctx.addPath(CGPath(roundedRect: line, cornerWidth: 48, cornerHeight: 48, transform: nil)); ctx.clip()
            gradient(line, [red, orange, pink]); ctx.restoreGState()
            bar(220, 548, 400, 96, ink)
        case "e":
            bar(300, 232, 150, 40, red)
            let p = NSAttributedString(string: "P", attributes: [.font: NSFont.systemFont(ofSize: 560, weight: .black), .foregroundColor: NSColor(cgColor: ink)!])
            p.draw(at: NSPoint(x: 284, y: 214))
            let line = CGRect(x: 300, y: 790, width: 424, height: 44)
            ctx.saveGState(); ctx.addPath(CGPath(roundedRect: line, cornerWidth: 22, cornerHeight: 22, transform: nil)); ctx.clip()
            gradient(line, [red, orange, pink]); ctx.restoreGState()
        case "f":
            gradient(body, [orange, red, pink], vertical: true)
            bar(236, 330, 552, 104, white)
            bar(236, 502, 552, 48, white.copy(alpha: 0.8)!)
            bar(236, 610, 380, 48, white.copy(alpha: 0.8)!)
        default:
            bar(176, 196, 672, 18, pink); gradient(CGRect(x: 176, y: 196, width: 672, height: 18), [red, orange, pink])
            let hero = CGRect(x: 176, y: 264, width: 672, height: 564)
            picture(hero, 64)
            bar(232, 652, 460, 52, white); bar(232, 730, 300, 40, white.copy(alpha: 0.85)!)
        }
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

// d 款拆成兩層，畫在 .icon 的 1024 畫布上（整張就是圖示主體，系統自己裁圓角）
func layer(_ name: String) -> NSImage {
    NSImage(size: NSSize(width: 1024, height: 1024), flipped: true) { _ in
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x: 1024 / 824, y: 1024 / 824); ctx.translateBy(x: -100, y: -100)
        if name == "line" {
            let line = CGRect(x: 220, y: 380, width: 584, height: 96)
            ctx.addPath(CGPath(roundedRect: line, cornerWidth: 48, cornerHeight: 48, transform: nil)); ctx.clip()
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [red, orange, pink] as CFArray, locations: nil)!
            ctx.drawLinearGradient(g, start: CGPoint(x: line.minX, y: line.midY), end: CGPoint(x: line.maxX, y: line.midY), options: [])
        } else {
            ctx.setFillColor(ink); ctx.addPath(CGPath(roundedRect: CGRect(x: 220, y: 548, width: 400, height: 96), cornerWidth: 48, cornerHeight: 48, transform: nil)); ctx.fillPath()
        }
        return true
    }
}

let args = CommandLine.arguments
if args[1] == "icon" {
    let dir = args[2] + "/Mac/Resources/AppIcon.icon/"
    try! FileManager.default.createDirectory(atPath: dir + "Assets", withIntermediateDirectories: true)
    for name in ["line", "headline"] { try! png(layer(name), 1024).write(to: URL(fileURLWithPath: dir + "Assets/\(name).png")) }
    let json = """
    {
      "fill" : { "solid" : "srgb:1.00000,1.00000,1.00000,1.00000" },
      "groups" : [
        {
          "layers" : [
            { "glass" : false, "image-name" : "line.png", "name" : "line" },
            { "glass" : false, "image-name" : "headline.png", "name" : "headline" }
          ],
          "lighting" : "combined",
          "shadow" : { "kind" : "none", "opacity" : 0 },
          "specular" : false,
          "translucency" : { "enabled" : false, "value" : 0 }
        }
      ],
      "supported-platforms" : { "squares" : [ "macOS" ] }
    }
    """
    try! json.write(toFile: dir + "icon.json", atomically: true, encoding: .utf8)
} else if args[1] == "preview" {
    // 三款各畫 512 和 64（看小尺寸），並排
    let sheet = NSImage(size: NSSize(width: 1760, height: 640), flipped: true) { _ in
        NSColor(white: 0.85, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 1760, height: 640).fill()
        for (i, v) in (args.count > 3 ? Array(args[3...]) : ["a", "b", "c"]).enumerated() {
            draw(v, 512).draw(in: NSRect(x: 40 + i * 580, y: 20, width: 512, height: 512))
            draw(v, 64).draw(in: NSRect(x: 40 + i * 580, y: 550, width: 64, height: 64))
            draw(v, 32).draw(in: NSRect(x: 120 + i * 580, y: 566, width: 32, height: 32))
            draw(v, 16).draw(in: NSRect(x: 170 + i * 580, y: 574, width: 16, height: 16))
        }
        return true
    }
    try! png(sheet, 1760, 640).write(to: URL(fileURLWithPath: args[2]))
} else {
    let dir = args[2] + "/Mac/Resources/Assets.xcassets/AppIcon.appiconset/"
    for size in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            try! png(draw(args[1], CGFloat(size * scale)), size * scale).write(to: URL(fileURLWithPath: dir + "Icon-MacOS-\(size)x\(size)@\(scale)x.png"))
        }
    }
}
