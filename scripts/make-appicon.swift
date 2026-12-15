import AppKit

// Rasterise the icon masters into the apps' AppIcon.appiconset PNGs: the
// macOS sizes from apps/ProtelesApp_macOS/icon-master.svg, and the iOS
// 1024 (opaque, full-bleed; iOS rounds the corners) from
// apps/ProtelesApp_iOS/icon-master.svg.
// Usage: swift scripts/make-appicon.swift
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)

func load(_ path: String) -> NSImage {
    let svg = root.appendingPathComponent(path)
    guard let master = NSImage(contentsOf: svg) else {
        FileHandle.standardError.write(Data("could not load \(svg.path)\n".utf8)); exit(1)
    }
    return master
}

func render(_ master: NSImage, _ px: Int, to out: URL, opaque: Bool = false) {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    rep.size = NSSize(width: px, height: px)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    master.draw(in: NSRect(x: 0, y: 0, width: px, height: px),
                from: .zero, operation: .copy, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    let url = out.appendingPathComponent("icon_\(px).png")
    try! (opaque ? flattened(rep, px) : rep).representation(using: .png, properties: [:])!.write(to: url)
    print("wrote \(out.lastPathComponent)/icon_\(px).png")
}

/// The same pixels with no alpha channel, as iOS wants its icon. (AppKit
/// can't draw into a bitmap without alpha, so draw with it, then copy.)
func flattened(_ rep: NSBitmapImageRep, _ px: Int) -> NSBitmapImageRep {
    let context = CGContext(
        data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    context.draw(rep.cgImage!, in: CGRect(x: 0, y: 0, width: px, height: px))
    return NSBitmapImageRep(cgImage: context.makeImage()!)
}

let mac = load("apps/ProtelesApp_macOS/icon-master.svg")
let macOut = root.appendingPathComponent("apps/ProtelesApp_macOS/Sources/Assets.xcassets/AppIcon.appiconset")
for px in [16, 32, 64, 128, 256, 512, 1024] { render(mac, px, to: macOut) }

let ios = load("apps/ProtelesApp_iOS/icon-master.svg")
let iosOut = root.appendingPathComponent("apps/ProtelesApp_iOS/Sources/Assets.xcassets/AppIcon.appiconset")
render(ios, 1024, to: iosOut, opaque: true)
