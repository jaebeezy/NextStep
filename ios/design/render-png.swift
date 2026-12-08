// Renders an SVG to a square PNG, scaled to fit and centered.
// Usage: swift render-png.swift <input.svg> <output.png> <size> [opaque]
// "opaque" writes no alpha channel over white, as the App Store wants for app icons.
import AppKit

let args = CommandLine.arguments
guard (4...5).contains(args.count), let size = Int(args[3]),
      let image = NSImage(contentsOf: URL(fileURLWithPath: args[1])) else {
    FileHandle.standardError.write("usage: render-png <input.svg> <output.png> <size> [opaque]\n".data(using: .utf8)!)
    exit(1)
}
let opaque = args.count == 5 && args[4] == "opaque"

let alpha: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: alpha.rawValue)!
let side = CGFloat(size)
if opaque {
    context.setFillColor(.white)
    context.fill(CGRect(x: 0, y: 0, width: side, height: side))
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
let scale = min(side / image.size.width, side / image.size.height)
let drawn = NSSize(width: image.size.width * scale, height: image.size.height * scale)
image.draw(in: NSRect(x: (side - drawn.width) / 2, y: (side - drawn.height) / 2,
                      width: drawn.width, height: drawn.height))
NSGraphicsContext.restoreGraphicsState()

let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: args[2]))
