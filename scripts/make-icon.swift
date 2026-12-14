// Renders Resources/AppIcon.icns from the Clawd sprite's `base` grid in ClawdSprite.swift,
// so the app icon always matches the mascot in the notch.
// Usage: swift scripts/make-icon.swift   (run from the repo root)
import AppKit

let root = FileManager.default.currentDirectoryPath
let source = try String(contentsOfFile: "\(root)/Sources/IslandCore/ClawdSprite.swift", encoding: .utf8)
guard let block = source.range(of: #"public static let base: \[String\] = \[([^\]]*)\]"#, options: .regularExpression) else {
    fatalError("base grid not found in ClawdSprite.swift")
}
let rows = source[block].split(separator: "\n").compactMap { line -> String? in
    guard let a = line.firstIndex(of: "\""), let b = line.lastIndex(of: "\""), a < b else { return nil }
    return String(line[line.index(after: a)..<b])
}.filter { $0.contains("O") }   // drop fully empty rows so the sprite is centred on its visible pixels

let body = NSColor(srgbRed: 215/255, green: 119/255, blue: 87/255, alpha: 1)
let background = NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1)
let pixelAspect: CGFloat = 2   // same as ClawdSprite.pixelAspect

func render(_ size: Int) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    // macOS icon grid: 824/1024 rounded square, centred.
    let inset = s * 100 / 1024
    let tile = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    background.setFill()
    NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225).fill()

    // Centre on the filled pixels, not the padded grid.
    let filled = rows.flatMap { $0.enumerated().filter { $0.element != "." }.map(\.offset) }
    let first = filled.min() ?? 0, cols = (filled.max() ?? 0) - first + 1
    let unit = (tile.width * 0.74 / CGFloat(cols)).rounded(.down)   // whole pixels stay crisp
    let w = unit * CGFloat(cols), h = unit * pixelAspect * CGFloat(rows.count)
    let ox = (tile.midX - w / 2).rounded(), oy = (tile.midY - h / 2).rounded()
    for (r, row) in rows.enumerated() {
        for (c, kind) in row.enumerated() where kind != "." {
            (kind == "E" ? NSColor.black : body).setFill()
            let y = oy + h - CGFloat(r + 1) * unit * pixelAspect   // row 0 at the top
            NSRect(x: ox + CGFloat(c - first) * unit, y: y, width: unit, height: unit * pixelAspect).fill()
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", "\(root)/Resources/AppIcon.icns"]
try p.run(); p.waitUntilExit()
guard p.terminationStatus == 0 else { fatalError("iconutil failed") }
try render(1024).write(to: URL(fileURLWithPath: "\(root)/.plans/shots/30-app-icon.png"))
print("Wrote Resources/AppIcon.icns (\(rows.count) sprite rows)")
