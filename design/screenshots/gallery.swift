// Builds 3:2 gallery images for the portfolio (three App Store screenshots side by side).
// Run from the project folder: swift design/screenshots/gallery.swift <dipstick.jpg> <out-folder>
import AppKit

let args = CommandLine.arguments
let W = 2400, H = 1600
let sets: [(name: String, shots: [String])] = [
    ("stayfit-gallery-1", ["1-today", "2-log", "3-history"]),
    ("stayfit-gallery-2", ["4-friends", "5-friend", "6-xp"]),
]
let ref = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: args[1])))!
let bg = ref.colorAt(x: 20, y: 20)!.usingColorSpace(.sRGB)!

for set in sets {
    let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(bg.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
    let h: CGFloat = 1460, w = h * 1320 / 2868, gap: CGFloat = 60
    let x0 = (CGFloat(W) - (w * 3 + gap * 2)) / 2
    for (i, name) in set.shots.enumerated() {
        let url = URL(fileURLWithPath: "design/screenshots/appstore/\(name).png")
        let src = NSImage(contentsOf: url)!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        let rect = CGRect(x: x0 + CGFloat(i) * (w + gap), y: (CGFloat(H) - h) / 2, width: w, height: h)
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 28, cornerHeight: 28, transform: nil))
        ctx.clip()
        ctx.interpolationQuality = .high
        ctx.draw(src, in: rect)
        ctx.restoreGState()
    }
    let out = URL(fileURLWithPath: args[2]).appendingPathComponent("\(set.name).jpg")
    try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.8])!.write(to: out)
    print("wrote \(out.path)")
}
