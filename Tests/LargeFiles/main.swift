import Foundation

let fm = FileManager.default
let base = fm.temporaryDirectory.appending(path: "crapnuke-large-\(UUID().uuidString)")
let home = base.appending(path: "home"), bin = base.appending(path: "bin")
func make(_ path: String, _ bytes: Int = 20_000) {
    let url = home.appending(path: path)
    try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! Data(repeating: 1, count: bytes).write(to: url)
}
func exists(_ path: String) -> Bool { fm.fileExists(atPath: home.appending(path: path).path) }
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { failures += 1 } }

make("Downloads/big.bin"); make("Documents/deep/old.bin"); make("Desktop/small.txt", 10)
make("Pictures/Test.photoslibrary/originals/p.jpg"); make("Music/Music/Media/song.m4a")
make("Movies/TV/show.mov"); make("Other/outside.bin")
try! fm.setAttributes([.modificationDate: Date.now.addingTimeInterval(-800 * 86400)],
                      ofItemAtPath: home.appending(path: "Documents/deep/old.bin").path)
try! fm.createSymbolicLink(at: home.appending(path: "Downloads/link"), withDestinationURL: home.appending(path: "Other"))
try! fm.createDirectory(at: bin, withIntermediateDirectories: true)

var engine = LargeFileEngine()
engine.home = home
engine.minimumSize = 15_000
engine.moveToTrash = { try fm.moveItem(at: $0, to: bin.appending(path: $0.lastPathComponent)) }

let found = engine.scan().files
check(Set(found.map(\.name)) == ["big.bin", "old.bin"], "finds large files only, skips libraries, links and other folders")
check(found.first { $0.name == "old.bin" }?.isOld == true && found.first { $0.name == "big.bin" }?.isOld == false, "marks old files")
let bad = ["Other/outside.bin", "Music/Music/Media/song.m4a", "Downloads/../Other/outside.bin", "Downloads/link/outside.bin"]
    .map { LargeFile(url: home.appending(path: $0), size: 1, modified: .now) }
check(engine.clean(bad).failed.count == 4 && exists("Other/outside.bin"), "refuses off-limits and outside files")
let done = engine.clean(found.filter { $0.name == "big.bin" })
check(done.removed.count == 1 && !exists("Downloads/big.bin") && exists("Documents/deep/old.bin"), "moves only the chosen file")
let stopped = DispatchSemaphore(value: 0)
var empty = false
Task.detached {
    withUnsafeCurrentTask { $0?.cancel() }
    empty = engine.scan().files.isEmpty
    stopped.signal()
}
stopped.wait()
check(empty, "a cancelled large file scan stops")
try! fm.removeItem(at: base)
exit(failures == 0 ? 0 : 1)
