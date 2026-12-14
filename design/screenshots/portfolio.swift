// Builds the portfolio card image (2400 x 1350, four screens on navy, like dipstick.jpg).
// Run from the project folder: swift design/screenshots/portfolio.swift <dipstick.jpg> <out.jpg>
import AppKit

let args = CommandLine.arguments
let W = 2400, H = 1350
let shots = ["1-today", "3-history", "4-friends", "6-xp"]

// Take the background color from the Dipstick image so the two cards match.
let ref = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: args[1])))!
let bg = ref.colorAt(x: 20, y: 20)!.usingColorSpace(.sRGB)!

let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.setFillColor(bg.cgColor)
ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))

let phoneW: CGFloat = 483, phoneH: CGFloat = 1050, gap: CGFloat = 45
let startX = (CGFloat(W) - (phoneW * 4 + gap * 3)) / 2
let top: CGFloat = 150
for (i, name) in shots.enumerated() {
    let url = URL(fileURLWithPath: "design/screenshots/raw/\(name).png")
    guard let src = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        print("missing \(name)"); continue
    }
    // CoreGraphics' origin is bottom-left.
    let rect = CGRect(x: startX + CGFloat(i) * (phoneW + gap), y: CGFloat(H) - top - phoneH, width: phoneW, height: phoneH)
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 48, cornerHeight: 48, transform: nil))
    ctx.clip()
    ctx.interpolationQuality = .high
    ctx.draw(src, in: rect)
    ctx.restoreGState()
}

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])!.write(to: URL(fileURLWithPath: args[2]))
print("wrote \(args[2])")
