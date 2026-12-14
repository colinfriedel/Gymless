// Frames raw Simulator screenshots for the App Store (6.9" display, 1320 x 2868).
// Run from the project folder: swift design/screenshots/frame.swift
import AppKit

let W: CGFloat = 1320, H: CGFloat = 2868
let base = URL(fileURLWithPath: "design/screenshots")

let slides: [(file: String, title: String, subtitle: String)] = [
    ("1-today", "One goal a day.\nEvery rep counts.", "Your daily targets, filling up as you go"),
    ("2-log", "Log a set\nin seconds", "Type it, tap +5, done"),
    ("3-history", "Watch the\nstreak grow", "Every cleared day, at a glance"),
    ("4-friends", "Train with\nyour friends", "See streaks and today's progress"),
    ("5-friend", "Cheer them on", "Send kudos when a friend finishes their day"),
    ("6-xp", "Level up\nas you train", "Earn XP, unlock titles, raise the bar"),
]

func paragraph(_ align: NSTextAlignment, spacing: CGFloat = 0) -> NSParagraphStyle {
    let p = NSMutableParagraphStyle()
    p.alignment = align
    p.lineSpacing = spacing
    return p
}

for slide in slides {
    guard let shot = NSImage(contentsOf: base.appendingPathComponent("raw/\(slide.file).png")) else {
        print("missing \(slide.file)"); continue
    }
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    // AppKit's origin is bottom-left; flip so y grows downward like the screen.
    ctx.translateBy(x: 0, y: H)
    ctx.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)

    // Background: near-black with a soft green glow behind the phone.
    NSGradient(colors: [NSColor(red: 0.04, green: 0.07, blue: 0.06, alpha: 1),
                        NSColor(red: 0.05, green: 0.16, blue: 0.10, alpha: 1)])!
        .draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: -90)
    NSGradient(colors: [NSColor(red: 0.20, green: 0.85, blue: 0.45, alpha: 0.28), .clear])!
        .draw(fromCenter: NSPoint(x: W / 2, y: H * 0.62), radius: 0, toCenter: NSPoint(x: W / 2, y: H * 0.62),
              radius: W * 0.75, options: [])

    // Headline and subtitle.
    let title = NSAttributedString(string: slide.title, attributes: [
        .font: NSFont.systemFont(ofSize: 104, weight: .heavy),
        .foregroundColor: NSColor.white,
        .paragraphStyle: paragraph(.center, spacing: -6),
    ])
    let titleRect = NSRect(x: 60, y: 150, width: W - 120, height: 280)
    title.draw(with: titleRect, options: [.usesLineFragmentOrigin])
    let titleHeight = title.boundingRect(with: titleRect.size, options: [.usesLineFragmentOrigin]).height
    let subtitle = NSAttributedString(string: slide.subtitle, attributes: [
        .font: NSFont.systemFont(ofSize: 50, weight: .medium),
        .foregroundColor: NSColor(red: 0.55, green: 0.90, blue: 0.65, alpha: 1),
        .paragraphStyle: paragraph(.center),
    ])
    subtitle.draw(with: NSRect(x: 60, y: 150 + titleHeight + 28, width: W - 120, height: 80), options: [.usesLineFragmentOrigin])

    // The screenshot, scaled down with rounded corners and a thin bezel.
    let scale: CGFloat = 0.78
    let sw = W * scale, sh = H * scale
    let frame = NSRect(x: (W - sw) / 2, y: H - sh - 70, width: sw, height: sh)
    let radius: CGFloat = 78
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.6)
    shadow.shadowBlurRadius = 60
    shadow.shadowOffset = NSSize(width: 0, height: 20)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSColor(white: 0.18, alpha: 1).setFill()
    NSBezierPath(roundedRect: frame.insetBy(dx: -14, dy: -14), xRadius: radius + 14, yRadius: radius + 14).fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: frame, xRadius: radius, yRadius: radius).addClip()
    shot.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.restoreGraphicsState()
    // App Store Connect rejects images with transparency, so save without alpha.
    let out = base.appendingPathComponent("appstore/\(slide.file).png")
    let cg = rep.cgImage!
    let opaque = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0,
                           space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    opaque.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
    let final = NSBitmapImageRep(cgImage: opaque.makeImage()!)
    try! final.representation(using: .png, properties: [:])!.write(to: out)
    print("wrote \(out.path)")
}
