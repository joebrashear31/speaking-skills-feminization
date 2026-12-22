// Run from the repository root with swift docs/brand/RenderIcon.swift.
import AppKit

let catalog = URL(fileURLWithPath: "VoiceScope/Assets.xcassets/AppIcon.appiconset")
for (name, size) in ["20@2x":40, "20@3x":60, "29@2x":58, "29@3x":87, "40@2x":80, "40@3x":120, "60@2x":120, "60@3x":180, "1024":1024] {
    let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: rgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.scaleBy(x: CGFloat(size)/1024, y: CGFloat(size)/1024)
    let colors = [CGColor(red: 0.06, green: 0.12, blue: 0.23, alpha: 1), CGColor(red: 0.08, green: 0.21, blue: 0.48, alpha: 1)]
    ctx.drawLinearGradient(CGGradient(colorsSpace: rgb, colors: colors as CFArray, locations: nil)!, start: .zero, end: CGPoint(x: 1024, y: 1024), options: [])
    ctx.setLineCap(.round)
    ctx.setLineWidth(98)
    for (index, low) in [CGFloat(550), 363, 178, 363, 550].enumerated() {
        let x = CGFloat(200 + 156 * index)
        ctx.setStrokeColor(index < 2 ? CGColor(gray: 1, alpha: 1) : CGColor(red: 0.36, green: 0.77, blue: 1, alpha: 1))
        ctx.move(to: CGPoint(x: x, y: low))
        ctx.addLine(to: CGPoint(x: x, y: low + (index == 2 ? 428 : 258)))
        ctx.strokePath()
    }
    let png = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
    try png.write(to: catalog.appendingPathComponent("AppIcon-\(name).png"))
}
