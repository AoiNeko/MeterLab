import CoreGraphics
import Foundation
import ImageIO

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
let base = CGColor(red: 0.065, green: 0.162, blue: 0.235, alpha: 1)
let accent = CGColor(red: 0.323, green: 0.878, blue: 0.741, alpha: 1)
let space = CGColorSpaceCreateDeviceRGB()

for pixels in [16, 32, 64, 128, 256, 512, 1024] {
    guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
    let ratio = CGFloat(pixels) / 1024
    context.scaleBy(x: ratio, y: ratio)
    let tile = CGPath(roundedRect: CGRect(x: 90, y: 90, width: 844, height: 844),
                      cornerWidth: 186, cornerHeight: 186, transform: nil)
    context.setFillColor(base)
    context.addPath(tile)
    context.fillPath()
    context.setStrokeColor(accent)
    context.setLineJoin(.round)
    context.setLineCap(.round)
    context.setLineWidth(52)
    context.move(to: CGPoint(x: 235, y: 612))
    context.addLine(to: CGPoint(x: 235, y: 695))
    context.addLine(to: CGPoint(x: 789, y: 695))
    context.addLine(to: CGPoint(x: 789, y: 612))
    context.move(to: CGPoint(x: 235, y: 406))
    context.addLine(to: CGPoint(x: 235, y: 326))
    context.addLine(to: CGPoint(x: 789, y: 326))
    context.addLine(to: CGPoint(x: 789, y: 406))
    context.strokePath()
    context.setStrokeColor(CGColor(gray: 1, alpha: 1))
    context.move(to: CGPoint(x: 230, y: 510))
    context.addLine(to: CGPoint(x: 396, y: 510))
    context.addLine(to: CGPoint(x: 455, y: 596))
    context.addLine(to: CGPoint(x: 554, y: 419))
    context.addLine(to: CGPoint(x: 627, y: 510))
    context.addLine(to: CGPoint(x: 794, y: 510))
    context.strokePath()
    let path = directory.appendingPathComponent("app_icon_\(pixels).png")
    guard let image = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(path as CFURL, "public.png" as CFString, 1, nil) else { exit(1) }
    CGImageDestinationAddImage(destination, image, nil)
    if !CGImageDestinationFinalize(destination) { exit(1) }
}
