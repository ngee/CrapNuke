import CoreGraphics
import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { failures += 1 } }
func kind(_ screenshot: Bool, _ favorite: Bool, _ utility: Bool, _ score: Float) -> ClutterKind? {
    ClutterEngine.kind(screenshot: screenshot, favorite: favorite, utility: utility, score: score)
}

// Sorting rules only: no photo library is opened.
check(kind(true, false, false, 0) == .screenshots && kind(false, false, true, 0) == .snapshots
      && kind(false, false, false, -0.8) == .poor, "sorts into the three groups")
check(kind(false, false, false, 0.2) == nil, "leaves ordinary photos out")
check(kind(true, true, true, -1) == nil, "never lists favorites")

let c = CGContext(data: nil, width: 360, height: 360, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
c.setFillColor(red: 1, green: 1, blue: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: 360, height: 360))
c.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
for i in 0..<14 { c.fill(CGRect(x: 30, y: 20 + i * 24, width: 180 + (i % 3) * 50, height: 9)) }
if #available(macOS 15, *) {
    let rating = ClutterEngine.rate(c.makeImage()!)
    check(rating != nil, "Apple's picture rating runs (page of lines: utility \(rating?.utility ?? false), score \(rating?.score ?? 0))")
}
exit(failures == 0 ? 0 : 1)
