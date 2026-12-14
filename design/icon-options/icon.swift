import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let S: CGFloat = 1024
func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((h >> 16) & 0xff)/255, green: CGFloat((h >> 8) & 0xff)/255, blue: CGFloat(h & 0xff)/255, alpha: a)
}
let green = rgb(0x34C759), green2 = rgb(0x1E9E46), white = rgb(0xFFFFFF)

func ctx() -> CGContext {
    CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
}
func gradient(_ c: CGContext, _ top: CGColor, _ bottom: CGColor) {
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [top, bottom] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(g, start: CGPoint(x: 0, y: S), end: CGPoint(x: 0, y: 0), options: [])
}
func rr(_ c: CGContext, _ cx: CGFloat, _ cy: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ color: CGColor) {
    c.setFillColor(color)
    c.addPath(CGPath(roundedRect: CGRect(x: cx - w/2, y: cy - h/2, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil))
    c.fillPath()
}
/// Horizontal dumbbell centered at (cx, cy), scaled by k.
func dumbbell(_ c: CGContext, _ cx: CGFloat, _ cy: CGFloat, _ k: CGFloat, _ color: CGColor, handle: CGColor? = nil) {
    rr(c, cx, cy, 380*k, 46*k, 23*k, handle ?? color)
    for s in [-1.0, 1.0] as [CGFloat] {
        rr(c, cx + s*175*k, cy, 74*k, 330*k, 30*k, color)
        rr(c, cx + s*255*k, cy, 62*k, 240*k, 26*k, color)
        rr(c, cx + s*308*k, cy, 40*k, 90*k, 14*k, color)
    }
}
func save(_ c: CGContext, _ name: String) {
    let img = c.makeImage()!
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: name) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d)
}

// A: dark, white dumbbell over a green progress bar
do {
    let c = ctx()
    gradient(c, rgb(0x1C1C1E), rgb(0x0A0A0B))
    dumbbell(c, 512, 590, 1.05, white)
    rr(c, 512, 300, 640, 70, 35, rgb(0xFFFFFF, 0.14))
    rr(c, 512 - 640/2 + 460/2, 300, 460, 70, 35, green)
    save(c, "A.png")
}
// B: green, white dumbbell inside a progress ring (like the Today tiles)
do {
    let c = ctx()
    gradient(c, rgb(0x3DDC6A), green2)
    let center = CGPoint(x: 512, y: 512), r: CGFloat = 360
    c.setLineWidth(70); c.setLineCap(.round)
    c.setStrokeColor(rgb(0xFFFFFF, 0.28))
    c.addArc(center: center, radius: r, startAngle: 0, endAngle: .pi*2, clockwise: false); c.strokePath()
    c.setStrokeColor(white)
    c.addArc(center: center, radius: r, startAngle: .pi/2, endAngle: .pi/2 - .pi*2*0.75, clockwise: true); c.strokePath()
    c.saveGState(); c.translateBy(x: 512, y: 512); c.rotate(by: -.pi/4)
    dumbbell(c, 0, 0, 0.78, white); c.restoreGState()
    save(c, "B.png")
}
// C: dark, green dumbbell whose handle is a filling progress bar
do {
    let c = ctx()
    gradient(c, rgb(0x1C1C1E), rgb(0x0A0A0B))
    let k: CGFloat = 1.25
    dumbbell(c, 512, 512, k, green, handle: rgb(0xFFFFFF, 0.2))
    // fill 60% of the handle from the left plate
    rr(c, 512 - 190*k + (380*k*0.6)/2, 512, 380*k*0.6, 46*k, 23*k, white)
    for s in [-1.0, 1.0] as [CGFloat] { rr(c, 512 + s*175*k, 512, 74*k, 330*k, 30*k, green) }
    save(c, "C.png")
}
