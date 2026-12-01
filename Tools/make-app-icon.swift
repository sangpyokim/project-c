// 앱 아이콘(1024×1024, 알파 없음)을 그린다.
// 사용: swift Tools/make-app-icon.swift App/Assets.xcassets/AppIcon.appiconset/AppIcon.png
import AppKit
import CoreGraphics

let size = 1024
let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        red: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
) else { fatalError("context") }

// 배경: 대각선 그라데이션 (인디고 → 진한 파랑)
let background = CGGradient(colorsSpace: space, colors: [color(0x5C7CFA), color(0x3B5BDB), color(0x2B3FA8)] as CFArray, locations: [0, 0.55, 1])!
ctx.drawLinearGradient(background, start: CGPoint(x: 0, y: CGFloat(size)), end: CGPoint(x: CGFloat(size), y: 0), options: [])

let cardSize = CGSize(width: 540, height: 660)
let cardRect = CGRect(x: -cardSize.width / 2, y: -cardSize.height / 2, width: cardSize.width, height: cardSize.height)
let corner: CGFloat = 72
let center = CGPoint(x: 512, y: 500)

func card(rotation degrees: CGFloat, offset: CGPoint, fill: CGColor, shadow: Bool, draw: ((CGContext) -> Void)? = nil) {
    ctx.saveGState()
    ctx.translateBy(x: center.x + offset.x, y: center.y + offset.y)
    ctx.rotate(by: degrees * .pi / 180)
    if shadow {
        ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: color(0x000000, 0.28))
    }
    ctx.addPath(CGPath(roundedRect: cardRect, cornerWidth: corner, cornerHeight: corner, transform: nil))
    ctx.setFillColor(fill)
    ctx.fillPath()
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    draw?(ctx)
    ctx.restoreGState()
}

func text(_ string: String, font: NSFont, color fill: NSColor, centeredAt point: CGPoint, in context: CGContext) {
    let attributed = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: fill])
    let line = CTLineCreateWithAttributedString(attributed)
    let bounds = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
    context.textPosition = CGPoint(x: point.x - bounds.midX, y: point.y - bounds.midY)
    CTLineDraw(line, context)
}

// 뒤 카드 (반투명, 왼쪽으로 기울임)
card(rotation: 11, offset: CGPoint(x: -34, y: 26), fill: color(0xFFFFFF, 0.38), shadow: false)

// 앞 카드: 위 "A", 구분선, 아래 "가"
card(rotation: -5, offset: CGPoint(x: 18, y: -8), fill: color(0xFFFFFF), shadow: true) { c in
    let latin = NSFont.systemFont(ofSize: 250, weight: .heavy)
    let hangul = NSFont(name: "AppleSDGothicNeo-Heavy", size: 245) ?? NSFont.systemFont(ofSize: 245, weight: .heavy)
    text("A", font: latin, color: NSColor(red: 0.13, green: 0.15, blue: 0.20, alpha: 1), centeredAt: CGPoint(x: 0, y: 150), in: c)

    c.setStrokeColor(color(0xDEE2E6))
    c.setLineWidth(10)
    c.setLineCap(.round)
    c.move(to: CGPoint(x: -190, y: 0))
    c.addLine(to: CGPoint(x: 190, y: 0))
    c.strokePath()

    text("가", font: hangul, color: NSColor(red: 0.97, green: 0.40, blue: 0.03, alpha: 1), centeredAt: CGPoint(x: 0, y: -158), in: c)
}

guard let image = ctx.makeImage() else { fatalError("image") }
let rep = NSBitmapImageRep(cgImage: image)
guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("png") }
try png.write(to: URL(fileURLWithPath: output))
print("wrote \(output) \(image.width)x\(image.height)")
