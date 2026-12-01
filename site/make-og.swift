// 1200×630 share card: the newspaper screenshot on the right, icon, name and tagline on the ink colour of the app icon.
//   swiftc make-og.swift -o /tmp/og && /tmp/og <icon.png> <paper.png> og-image.png
import AppKit
let args = CommandLine.arguments
let icon = NSImage(contentsOfFile: args[1])!
let shot = NSImage(contentsOfFile: args[2])!
let W: CGFloat = 1200, H: CGFloat = 630
let ink = NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1)
let red = NSColor(srgbRed: 0.89, green: 0.31, blue: 0.23, alpha: 1)
let img = NSImage(size: NSSize(width: W, height: H), flipped: false) { _ in
  ink.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
  // the front page, tilted off the right edge
  let sw: CGFloat = 900, sh = sw * shot.size.height / shot.size.width
  shot.draw(in: NSRect(x: 520, y: H - sh + 40, width: sw, height: sh))
  NSGradient(colors: [ink, ink.withAlphaComponent(0.9), ink.withAlphaComponent(0)], atLocations: [0, 0.42, 0.62], colorSpace: .sRGB)!.draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: 0)
  icon.draw(in: NSRect(x: 64, y: 410, width: 140, height: 140))
  NSAttributedString(string: "PRSS", attributes: [.font: NSFont.systemFont(ofSize: 96, weight: .bold), .foregroundColor: NSColor.white]).draw(at: NSPoint(x: 72, y: 270))
  NSAttributedString(string: "Your feeds, as a newspaper.", attributes: [.font: NSFont.systemFont(ofSize: 38, weight: .semibold), .foregroundColor: NSColor(white: 0.72, alpha: 1)]).draw(at: NSPoint(x: 76, y: 214))
  red.setFill(); NSBezierPath(ovalIn: NSRect(x: 78, y: 88, width: 14, height: 14)).fill()
  NSAttributedString(string: "Free · Open source · macOS", attributes: [.font: NSFont.systemFont(ofSize: 24, weight: .medium), .foregroundColor: NSColor(white: 0.5, alpha: 1)]).draw(at: NSPoint(x: 104, y: 80))
  return true }
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: W, height: H)
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
img.draw(in: NSRect(x: 0, y: 0, width: W, height: H)); NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[3]))
