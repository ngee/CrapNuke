import Foundation

let fm = FileManager.default
let base = fm.temporaryDirectory.appending(path: "crapnuke-space-\(UUID().uuidString)")
let home = base.appending(path: "home"), bin = base.appending(path: "bin")
func make(_ path: String, _ bytes: Int = 40_000) {
    let url = home.appending(path: path)
    try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! Data(repeating: 1, count: bytes).write(to: url)
}
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { failures += 1 } }
func find(_ n: SpaceNode, _ path: String) -> SpaceNode? {
    path.split(separator: "/").reduce(n) { node, part in node?.children.first { $0.name == part } }
}

make("Documents/project/big.bin"); make("Pictures/trip/Old.photoslibrary/p.jpg"); make("Library/Caches/x/a")
make("Music/Music/Media/song.m4a"); make("Downloads/tiny.txt", 10)
try! fm.createDirectory(at: bin, withIntermediateDirectories: true)

var engine = SpaceEngine()
engine.home = home
engine.detail = 20_000
engine.moveToTrash = { try fm.moveItem(at: $0, to: bin.appending(path: $0.lastPathComponent)) }

var root = engine.scan().root
check(root.size >= 160_000 && root.size == root.children.reduce(0) { $0 + $1.size }, "sizes add up")
for p in ["Documents", "Library", "Library/Caches", "Pictures/trip", "Music/Music"] {
    check(find(root, p).map { !engine.mayRemove($0) } == true, "protects \(p)")
}
check((try? engine.trash(find(root, "Pictures/trip")!)) == nil, "refuses a folder holding a photo library")
let project = find(root, "Documents/project")!
make("Documents/project/later.photoslibrary/p.jpg")
check((try? engine.trash(project)) == nil, "rechecks before moving")
try! fm.removeItem(at: home.appending(path: "Documents/project/later.photoslibrary"))
check((try? engine.trash(project)) != nil && !fm.fileExists(atPath: project.url.path), "moves an ordinary folder")
let before = root.size
_ = root.remove(project.id)
check(root.size == before - project.size && find(root, "Documents/project") == nil, "updates the map afterwards")
make("Library/CloudStorage/OneDrive/c.bin"); make("Library/Mobile Documents/i.bin"); make("Dropbox/d.bin")
func cloud(_ n: SpaceNode) -> [Bool] { ["Library/CloudStorage", "Library/Mobile Documents", "Dropbox"].map { find(n, $0) != nil } }
var seen: [Double] = []
engine.progress = { seen.append($0) }
check(cloud(engine.scan().root) == [false, false, false], "cloud drives left out by default")
check(!seen.isEmpty && seen == seen.sorted() && abs(seen.last! - 1) < 0.001, "progress rises to 100%")
engine.includeCloud = true
check(cloud(engine.scan().root) == [true, true, true], "cloud drives counted when switched on")
let stopped = DispatchSemaphore(value: 0)
var empty = false
Task.detached {
    withUnsafeCurrentTask { $0?.cancel() }
    empty = engine.scan().root.children.isEmpty
    stopped.signal()
}
stopped.wait()
check(empty, "a cancelled space scan stops")
try! fm.removeItem(at: base)
exit(failures == 0 ? 0 : 1)
