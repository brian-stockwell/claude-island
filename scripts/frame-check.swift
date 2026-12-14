// Measures the island's black shape in every ~16 ms frame of a screen recording.
//   screencapture -v -V 3 -R <x,y,w,h> clip.mov      (rect must start at the top edge, centred on the notch)
//   swift scripts/frame-check.swift clip.mov [outdir|-] [stepMs] [menuBarPx]
// For each frame: bounding box (width, height from the top edge) of the pure-black island below the
// menu bar. Prints one line per frame plus a summary:
// largest per-frame jump and direction changes (a smooth spring has one turn at most, for overshoot).
import AVFoundation
import AppKit

let args = CommandLine.arguments
guard args.count >= 2 else { print("usage: frame-check.swift clip.mov [outdir] [stepMs] [menuBarPx]"); exit(2) }
let url = URL(fileURLWithPath: args[1])
let outDir = args.count >= 3 && args[2] != "-" && !args[2].isEmpty ? args[2] : nil
let stepMs = args.count >= 4 ? Double(args[3])! : 16.6
let menuBarPx = args.count >= 5 ? Int(args[4])! : 70   // menu bar height in pixels (2x: 33 pt = 66 px)
if let outDir { try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true) }

let asset = AVURLAsset(url: url)
let gen = AVAssetImageGenerator(asset: asset)
gen.requestedTimeToleranceBefore = .zero
gen.requestedTimeToleranceAfter = .zero
let duration = CMTimeGetSeconds(asset.duration)

func isBlack(_ p: UnsafePointer<UInt8>, _ i: Int) -> Bool { p[i] < 8 && p[i + 1] < 8 && p[i + 2] < 8 }

var widths: [Int] = [], heights: [Int] = []
var t = 0.0, n = 0
while t < duration {
    let time = CMTime(seconds: t, preferredTimescale: 600)
    guard let cg = try? gen.copyCGImage(at: time, actualTime: nil) else { t += stepMs / 1000; continue }
    // Normalise to 8-bit RGBA (video frames come in other layouts).
    let w = cg.width, h = cg.height, bpp = 4, row = w * 4
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: row,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { break }
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    guard let raw = ctx.data else { break }
    let data = UnsafePointer<UInt8>(raw.assumingMemoryBound(to: UInt8.self))
    // Bounding box of pure-black pixels below the menu bar. The island is pure black; desktop and
    // window backgrounds aren't (checked: Claude's dark theme is ~rgb(17,24,39)); text inside the
    // island doesn't matter for a bounding box. Above the menu-bar line a full-screen space is black
    // edge to edge, so that band is skipped (height then reads as "menu bar only").
    var l = w, r = -1, bottom = menuBarPx - 1
    var y = menuBarPx
    while y < h {
        var x = 0
        while x < w {
            if isBlack(data, y * row + x * bpp) { if x < l { l = x }; if x > r { r = x }; if y > bottom { bottom = y } }
            x += 2
        }
        y += 2
    }
    let width = r >= l ? r - l + 1 : 0
    widths.append(width); heights.append(bottom + 1)
    print(String(format: "t=%6.1fms width=%4d height=%4d", t * 1000, width, bottom + 1))
    if let outDir {
        let f = URL(fileURLWithPath: outDir).appendingPathComponent(String(format: "f%04d.png", n))
        if let img = ctx.makeImage() { try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: f) }
    }
    n += 1; t += stepMs / 1000
}

func summary(_ name: String, _ xs: [Int]) {
    guard xs.count > 1 else { return }
    var maxJump = 0, turns = 0, lastDir = 0
    for i in 1..<xs.count {
        let d = xs[i] - xs[i - 1]
        maxJump = max(maxJump, abs(d))
        let dir = d > 1 ? 1 : (d < -1 ? -1 : 0)   // ignore 1 px noise
        if dir != 0 { if lastDir != 0 && dir != lastDir { turns += 1 }; lastDir = dir }
    }
    print("\(name): min=\(xs.min()!) max=\(xs.max()!) largest per-frame change=\(maxJump)px direction changes=\(turns)")
}
print("frames=\(n)")
summary("width", widths)
summary("height", heights)
