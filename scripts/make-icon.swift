// Draws the WildTick app icon (1024×1024 PNG) with Core Graphics.
// Usage: swift scripts/make-icon.swift <output.png>
// Then scripts/build-icon.sh turns it into Resources/AppIcon.icns.
//
// Design: sunset safari — violet→pink→orange sky, setting sun, savanna hills,
// an acacia tree, a big white paw print, and a green "tick" badge.

import AppKit
import CoreGraphics

let size = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

// Core Graphics has y going up; flip so (0,0) is top-left like a drawing app.
ctx.translateBy(x: 0, y: CGFloat(size))
ctx.scaleBy(x: 1, y: -1)

// MARK: Icon shape (Apple's macOS grid: 824 pt rounded square, centred, with a soft shadow)
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: rgb(0x000000, 0.35))
ctx.addPath(tilePath); ctx.setFillColor(rgb(0x5B2C83)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()

// MARK: Sky gradient
let sky = CGGradient(colorsSpace: cs,
                     colors: [rgb(0x3A1C71), rgb(0x8E2DE2), rgb(0xE9446A), rgb(0xFF8A3D), rgb(0xFFC65C)] as CFArray,
                     locations: [0, 0.28, 0.55, 0.78, 1])!
ctx.drawLinearGradient(sky, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 720), options: [.drawsAfterEndLocation])

// MARK: Sun with glow
let sunCenter = CGPoint(x: 700, y: 640)
let glow = CGGradient(colorsSpace: cs, colors: [rgb(0xFFE29A, 0.9), rgb(0xFFB347, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: sunCenter, startRadius: 90, endCenter: sunCenter, endRadius: 260, options: [])
ctx.setFillColor(rgb(0xFFE7A3))
ctx.fillEllipse(in: CGRect(x: sunCenter.x - 105, y: sunCenter.y - 105, width: 210, height: 210))

// MARK: Hills (back, then front)
func hill(_ points: [(CGFloat, CGFloat)], color: CGColor) {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 80, y: 960))
    p.addLine(to: CGPoint(x: 80, y: points[0].1))
    for i in 1..<points.count {
        let a = points[i - 1], b = points[i]
        let mid = CGPoint(x: (a.0 + b.0) / 2, y: (a.1 + b.1) / 2)
        p.addQuadCurve(to: mid, control: CGPoint(x: a.0, y: a.1))
    }
    p.addLine(to: CGPoint(x: 960, y: points.last!.1))
    p.addLine(to: CGPoint(x: 960, y: 960))
    p.closeSubpath()
    ctx.addPath(p); ctx.setFillColor(color); ctx.fillPath()
}
hill([(80, 700), (260, 655), (450, 690), (640, 670), (820, 640), (960, 660)], color: rgb(0xB23A6F))
hill([(80, 770), (240, 735), (420, 760), (620, 725), (800, 750), (960, 730)], color: rgb(0x6A1F5C))
hill([(80, 850), (300, 815), (520, 840), (740, 805), (960, 830)], color: rgb(0x2E0F3A))

// MARK: Acacia tree (flat umbrella canopy) on the left
ctx.setFillColor(rgb(0x2E0F3A))
ctx.setStrokeColor(rgb(0x2E0F3A))
ctx.setLineCap(.round)
let trunk = CGMutablePath()
trunk.move(to: CGPoint(x: 236, y: 760)); trunk.addLine(to: CGPoint(x: 254, y: 690))
trunk.addLine(to: CGPoint(x: 268, y: 690)); trunk.addLine(to: CGPoint(x: 270, y: 760)); trunk.closeSubpath()
ctx.addPath(trunk); ctx.fillPath()
ctx.setLineWidth(12)
ctx.move(to: CGPoint(x: 258, y: 705)); ctx.addLine(to: CGPoint(x: 212, y: 668)); ctx.strokePath()
ctx.move(to: CGPoint(x: 264, y: 700)); ctx.addLine(to: CGPoint(x: 314, y: 664)); ctx.strokePath()
ctx.fillEllipse(in: CGRect(x: 150, y: 640, width: 230, height: 46))
ctx.fillEllipse(in: CGRect(x: 185, y: 626, width: 150, height: 34))

ctx.restoreGState()   // end clip to tile

// MARK: Paw print (white, soft shadow), centred in the sky
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 24, color: rgb(0x2E0F3A, 0.45))
ctx.setFillColor(rgb(0xFFFFFF))

// Main pad: a rounded, slightly heart-shaped blob
let pad = CGMutablePath()
let cx: CGFloat = 512, cy: CGFloat = 515
pad.move(to: CGPoint(x: cx, y: cy - 30))
pad.addCurve(to: CGPoint(x: cx + 128, y: cy + 62), control1: CGPoint(x: cx + 62, y: cy - 82), control2: CGPoint(x: cx + 128, y: cy - 10))
pad.addCurve(to: CGPoint(x: cx + 48, y: cy + 128), control1: CGPoint(x: cx + 128, y: cy + 112), control2: CGPoint(x: cx + 92, y: cy + 128))
pad.addCurve(to: CGPoint(x: cx - 48, y: cy + 128), control1: CGPoint(x: cx + 20, y: cy + 128), control2: CGPoint(x: cx - 20, y: cy + 116))
pad.addCurve(to: CGPoint(x: cx - 128, y: cy + 62), control1: CGPoint(x: cx - 92, y: cy + 128), control2: CGPoint(x: cx - 128, y: cy + 112))
pad.addCurve(to: CGPoint(x: cx, y: cy - 30), control1: CGPoint(x: cx - 128, y: cy - 10), control2: CGPoint(x: cx - 62, y: cy - 82))
pad.closeSubpath()
ctx.addPath(pad); ctx.fillPath()

// Four toes, fanned out
func toe(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ angle: CGFloat) {
    ctx.saveGState()
    ctx.translateBy(x: x, y: y)
    ctx.rotate(by: angle * .pi / 180)
    ctx.fillEllipse(in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
    ctx.restoreGState()
}
toe(366, 392, 90, 116, -24)
toe(458, 312, 96, 126, -8)
toe(566, 312, 96, 126, 8)
toe(658, 392, 90, 116, 24)
ctx.restoreGState()

// MARK: Green tick badge, bottom right
let badgeCenter = CGPoint(x: 770, y: 770)
let r: CGFloat = 118
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 8), blur: 18, color: rgb(0x000000, 0.35))
ctx.setFillColor(rgb(0xFFFFFF))
ctx.fillEllipse(in: CGRect(x: badgeCenter.x - r - 14, y: badgeCenter.y - r - 14, width: 2 * (r + 14), height: 2 * (r + 14)))
ctx.restoreGState()
let green = CGGradient(colorsSpace: cs, colors: [rgb(0x5EE08A), rgb(0x16A34A)] as CFArray, locations: [0, 1])!
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: badgeCenter.x - r, y: badgeCenter.y - r, width: 2 * r, height: 2 * r))
ctx.clip()
ctx.drawLinearGradient(green, start: CGPoint(x: badgeCenter.x, y: badgeCenter.y - r),
                       end: CGPoint(x: badgeCenter.x, y: badgeCenter.y + r), options: [])
ctx.restoreGState()
ctx.setStrokeColor(rgb(0xFFFFFF))
ctx.setLineWidth(34)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.move(to: CGPoint(x: badgeCenter.x - 58, y: badgeCenter.y + 4))
ctx.addLine(to: CGPoint(x: badgeCenter.x - 14, y: badgeCenter.y + 48))
ctx.addLine(to: CGPoint(x: badgeCenter.x + 62, y: badgeCenter.y - 44))
ctx.strokePath()

// MARK: Save
let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("Wrote \(out)")
