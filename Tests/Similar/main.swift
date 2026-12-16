import CoreGraphics
import Foundation
import ImageIO
import Vision

let fm = FileManager.default
let base = fm.temporaryDirectory.appending(path: "crapnuke-sim-\(UUID().uuidString)")
let home = base.appending(path: "home"), bin = base.appending(path: "bin")
/// Draws a made-up "photo"; `shift` moves things a little, like a second shot.
func photo(_ path: String, scene: Int, shift: CGFloat = 0, quality: Double = 0.9) {
    let url = home.appending(path: path)
    try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let c = CGContext(data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    func fill(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) { c.setFillColor(red: r, green: g, blue: b, alpha: 1) }
    if scene == 0 {
        fill(0.5, 0.7, 1); c.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
        fill(0.2, 0.6, 0.2); c.fill(CGRect(x: 0, y: 0, width: 800, height: 220))
        fill(1, 0.85, 0); c.fillEllipse(in: CGRect(x: 560 + shift, y: 400, width: 130, height: 130))
        fill(0.7, 0.2, 0.1); c.fill(CGRect(x: 150 + shift, y: 180, width: 200, height: 160))
    } else {
        fill(0.1, 0.1, 0.1); c.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
        for i in 0..<12 {
            fill(0.9, 0.9, 0.9); c.fill(CGRect(x: 60, y: CGFloat(i) * 46 + 30, width: CGFloat(200 + i * 40), height: 16))
        }
    }
    let out = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil)!
    CGImageDestinationAddImage(out, c.makeImage()!, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    _ = CGImageDestinationFinalize(out)
}
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { failures += 1 } }

photo("Pictures/a.jpg", scene: 0); photo("Pictures/b.jpg", scene: 0, shift: 8, quality: 0.6)
photo("Pictures/other.jpg", scene: 1); photo("Desktop/Screenshot 1.jpg", scene: 0)
try! fm.createDirectory(at: bin, withIntermediateDirectories: true)

var engine = SimilarEngine()
engine.places.home = home
engine.minimumSize = 1
engine.moveToTrash = { try fm.moveItem(at: $0, to: bin.appending(path: $0.lastPathComponent)) }

let groups = engine.scan()
check(groups.count == 1 && Set(groups[0].files.map { $0.url.lastPathComponent }) == ["a.jpg", "b.jpg"],
      "groups look-alikes only, skipping screenshots")
if let group = groups.first {
    check(engine.clean(groups, ticked: Set(group.files.map(\.id))).removed.isEmpty, "never removes a whole group")
    check(engine.clean(groups, ticked: [group.files[1].id]).removed.count == 1 && fm.fileExists(atPath: group.files[0].url.path),
          "moves only the ticked photo")
}
// The rule for the Photos library, without touching any real library.
let shots = ["1", "2", "3"].map { LibraryPhoto(id: $0, date: .now, favorite: false) }
let album = [LibraryGroup(id: "1", photos: shots)]
check(PhotoLibraryEngine.removable(album, ticked: ["2", "3"], existing: ["1", "2", "3"]) == ["2", "3"]
      && PhotoLibraryEngine.removable(album, ticked: ["1", "2", "3"], existing: ["1", "2", "3"]).isEmpty
      && PhotoLibraryEngine.removable(album, ticked: ["2", "3"], existing: ["2", "3"]).isEmpty,
      "keeps one photo of every library group")
try! fm.removeItem(at: base)
exit(failures == 0 ? 0 : 1)
