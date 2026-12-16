import Foundation

let fm = FileManager.default
let base = fm.temporaryDirectory.appending(path: "crapnuke-dup-\(UUID().uuidString)")
let home = base.appending(path: "home"), bin = base.appending(path: "bin")
func make(_ path: String, _ byte: UInt8, _ count: Int = 200_000) {
    let url = home.appending(path: path)
    try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    var data = Data(repeating: 7, count: count); data[count - 1] = byte
    try! data.write(to: url)
}
func exists(_ p: String) -> Bool { fm.fileExists(atPath: home.appending(path: p).path) }
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { failures += 1 } }

make("Downloads/a.bin", 1); make("Documents/a copy.bin", 1); make("Desktop/a3.bin", 1)
make("Documents/differs-at-end.bin", 2); make("Downloads/tiny1", 1, 10); make("Documents/tiny2", 1, 10)
make("Music/Music/Media/a.bin", 1); make("Pictures/X.photoslibrary/a.bin", 1)
try! fm.linkItem(at: home.appending(path: "Downloads/a.bin"), to: home.appending(path: "Downloads/hardlink.bin"))
try! fm.createDirectory(at: bin, withIntermediateDirectories: true)

var engine = DuplicateEngine()
engine.places.home = home
engine.minimumSize = 1000
engine.moveToTrash = { try fm.moveItem(at: $0, to: bin.appending(path: $0.lastPathComponent)) }

let groups = engine.scan()
check(groups.count == 1 && groups[0].files.count == 3, "finds identical files only")
let ids = groups[0].files.map(\.id)
check(engine.clean(groups, ticked: Set(ids)).removed.isEmpty, "never removes every copy")

let keeper = groups[0].files[0], second = groups[0].files[1], third = groups[0].files[2]
let original = try! Data(contentsOf: keeper.url)
try! Data("changed".utf8).write(to: keeper.url)
check(engine.clean(groups, ticked: [second.id, third.id]).removed.count == 0, "stops if the kept copy changed")
try! original.write(to: keeper.url)
try! Data("changed".utf8).write(to: third.url)
let done = engine.clean(groups, ticked: [second.id, third.id])
check(done.removed.map(\.id) == [second.id] && done.failed.map(\.id) == [third.id], "removes only copies still identical")
check(fm.fileExists(atPath: keeper.url.path), "keeps the unticked copy")
let stopped = DispatchSemaphore(value: 0)
var empty = false
Task.detached {
    withUnsafeCurrentTask { $0?.cancel() }
    empty = engine.scan().isEmpty
    stopped.signal()
}
stopped.wait()
check(empty, "a cancelled duplicate scan stops")
try! fm.removeItem(at: base)
exit(failures == 0 ? 0 : 1)
