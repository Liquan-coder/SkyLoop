import AppKit
import CoreGraphics
import Foundation

// 程式產生多解析度 macOS AppIcon.iconset，再由 iconutil 轉為 AppIcon.icns
let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: generate-icon <output.iconset>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: args[1])
try? FileManager.default.removeItem(at: iconsetURL)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    // 圓角矩形底圖（macOS 圖示標準留邊）
    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let corner = rect.width * 0.225
    let roundedPath = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)

    ctx.saveGState()
    ctx.addPath(roundedPath)
    ctx.clip()

    // 深邃夜空到極光藍紫漸層
    let gradColors = [
        CGColor(red: 0.07, green: 0.11, blue: 0.27, alpha: 1.0),
        CGColor(red: 0.14, green: 0.30, blue: 0.62, alpha: 1.0),
        CGColor(red: 0.36, green: 0.25, blue: 0.72, alpha: 1.0)
    ] as CFArray
    let locations: [CGFloat] = [0.0, 0.55, 1.0]
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: gradColors, locations: locations) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.minX, y: rect.minY),
            end: CGPoint(x: rect.maxX, y: rect.maxY),
            options: []
        )
    }

    // 柔和極光光暈
    let glowColors = [
        CGColor(red: 0.35, green: 0.85, blue: 0.98, alpha: 0.45),
        CGColor(red: 0.35, green: 0.85, blue: 0.98, alpha: 0.0)
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0, 1]) {
        ctx.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: rect.midX + rect.width * 0.15, y: rect.midY + rect.height * 0.22),
            startRadius: 0,
            endCenter: CGPoint(x: rect.midX + rect.width * 0.15, y: rect.midY + rect.height * 0.22),
            endRadius: rect.width * 0.55,
            options: []
        )
    }

    // 循環光環（Loop 符號）
    let center = CGPoint(x: rect.midX, y: rect.midY)
    let radius = rect.width * 0.27
    let strokeWidth = max(1.5, rect.width * 0.075)
    ctx.setLineWidth(strokeWidth)
    ctx.setLineCap(.round)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.92))

    ctx.beginPath()
    ctx.addArc(center: center, radius: radius, startAngle: .pi * 0.18, endAngle: .pi * 1.82, clockwise: false)
    ctx.strokePath()

    // 內圈播放三角形
    let triSize = rect.width * 0.17
    let triPath = CGMutablePath()
    triPath.move(to: CGPoint(x: center.x - triSize * 0.35, y: center.y - triSize * 0.52))
    triPath.addLine(to: CGPoint(x: center.x - triSize * 0.35, y: center.y + triSize * 0.52))
    triPath.addLine(to: CGPoint(x: center.x + triSize * 0.62, y: center.y))
    triPath.closeSubpath()

    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
    ctx.addPath(triPath)
    ctx.fillPath()

    // 微妙內框亮邊
    ctx.restoreGState()
    ctx.setLineWidth(max(1.0, s * 0.008))
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
    ctx.addPath(roundedPath)
    ctx.strokePath()

    guard let image = ctx.makeImage() else { return nil }
    let rep = NSBitmapImageRep(cgImage: image)
    return rep.representation(using: .png, properties: [:])
}

for (filename, size) in specs {
    if let data = renderIcon(size: size) {
        try data.write(to: iconsetURL.appendingPathComponent(filename))
    }
}
print("Generated iconset at \(iconsetURL.path)")
