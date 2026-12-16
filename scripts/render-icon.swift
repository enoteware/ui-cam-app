import AppKit
import CoreGraphics

let side = 1024
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let canvas = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                       bytesPerRow: side * 4, space: colorSpace,
                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
canvas.translateBy(x: 0, y: CGFloat(side))
canvas.scaleBy(x: 1, y: -1)

func ink(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func round(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
}
func fill(_ path: CGPath, _ color: CGColor) {
    canvas.addPath(path)
    canvas.setFillColor(color)
    canvas.fillPath()
}
func gradient(_ path: CGPath, _ colors: [CGColor], from: CGPoint, to: CGPoint) {
    canvas.saveGState()
    canvas.addPath(path)
    canvas.clip()
    let gloss = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: nil)!
    canvas.drawLinearGradient(gloss, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    canvas.restoreGState()
}

let background = round(65, 66, 894, 894, 204)
canvas.saveGState()
canvas.setShadow(offset: CGSize(width: 0, height: -20), blur: 45, color: ink(0x0B2219, alpha: 0.32))
fill(background, ink(0x142D23))
canvas.restoreGState()
gradient(background, [ink(0x203B30), ink(0x152C24), ink(0x0B1B16)], from: CGPoint(x: 150,y: 105), to: CGPoint(x: 900,y: 920))
canvas.addPath(round(69, 70, 886, 886, 200))
canvas.setStrokeColor(ink(0xE0FAEC, alpha: 0.15))
canvas.setLineWidth(5)
canvas.strokePath()

let housing = round(217, 217, 590, 590, 140)
canvas.saveGState()
canvas.setShadow(offset: CGSize(width: 0,height: -14), blur: 30, color: ink(0x000000, alpha: 0.56))
fill(housing, ink(0x0D2219))
canvas.restoreGState()
fill(round(227, 227, 570, 570, 128), ink(0x11281F))
canvas.addPath(round(227, 227, 570, 570, 128))
canvas.setStrokeColor(ink(0x8AD5AF, alpha: 0.22)); canvas.setLineWidth(5); canvas.strokePath()

// Three tiles form a camera wall. The last tile holds the lens.
let sideTile = 202.0
let tiles = [
    (294.0, 294.0, UInt32(0xC1F3D6), UInt32(0x89D5AB)),
    (528.0, 294.0, UInt32(0x7EC8A0), UInt32(0x4E9B78)),
    (294.0, 528.0, UInt32(0x72B995), UInt32(0x438C6B))
]
for (x, y, top, bottom) in tiles {
    gradient(round(x, y, sideTile, sideTile, 53), [ink(top), ink(bottom)],
             from: CGPoint(x: x,y: y), to: CGPoint(x: x + sideTile,y: y + sideTile))
}
let lens = CGPoint(x: 629, y: 629)
func circle(_ radius: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: lens.x-radius, y: lens.y-radius, width: radius*2, height: radius*2), transform: nil)
}
gradient(circle(101), [ink(0xD6FAE2), ink(0x6BCCA0)], from: CGPoint(x: 540,y: 530), to: CGPoint(x: 720,y: 730))
fill(circle(67), ink(0x10281E))
gradient(circle(39), [ink(0x5DB792), ink(0x244D3C)], from: CGPoint(x: 595,y: 595), to: CGPoint(x: 662,y: 663))
fill(CGPath(ellipseIn: CGRect(x: 602, y: 603, width: 20, height: 20), transform: nil), ink(0xD6FAE2))

let result = NSBitmapImageRep(cgImage: canvas.makeImage()!)
try result.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
