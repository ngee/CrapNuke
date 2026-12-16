import Foundation

let fm = FileManager.default
let base = fm.temporaryDirectory.appending(path: "crapnuke-test-\(UUID().uuidString)")
let home = base.appending(path: "home"), bin = base.appending(path: "bin")
func make(_ path: String) {
    let url = home.appending(path: path)
    try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! Data(repeating: 1, count: 8192).write(to: url)
}
func exists(_ path: String) -> Bool { fm.fileExists(atPath: home.appending(path: path).path) }
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { failures += 1 } }

make("Library/Caches/com.example.app/a"); make("Library/Caches/com.apple.thing/a")
make("Library/Logs/example.log"); make("Library/Developer/Xcode/DerivedData/Proj/a")
make(".Trash/old.txt"); make("Documents/precious.txt")
try! fm.createSymbolicLink(at: home.appending(path: "Library/Caches/link"), withDestinationURL: home.appending(path: "Documents"))
try! fm.createDirectory(at: bin, withIntermediateDirectories: true)

var engine = JunkEngine()
engine.home = home
engine.moveToTrash = { try fm.moveItem(at: $0, to: bin.appending(path: $0.lastPathComponent)) }

let scan = engine.scan()
check(Set(scan.items.map(\.name)) == ["com.example.app", "example.log", "Proj", "old.txt"], "finds junk, skips Apple caches and links")
check(exists("Library/Caches/com.example.app/a") && exists(".Trash/old.txt"), "scan removes nothing")

_ = engine.clean([])
check(exists("Library/Logs/example.log"), "nothing ticked, nothing removed")

let outside = JunkItem(url: home.appending(path: "Documents/precious.txt"), category: .caches, size: 1)
let sneaky = JunkItem(url: home.appending(path: "Library/Caches/../../Documents/precious.txt"), category: .trash, size: 1)
check(engine.clean([outside, sneaky]).failed.count == 2 && exists("Documents/precious.txt"), "refuses files outside junk folders")

let done = engine.clean(scan.items.filter { $0.name != "example.log" })
check(done.removed.count == 3 && done.failed.isEmpty, "removes the ticked items")
check(exists("Library/Logs/example.log"), "leaves unticked items")
check(!exists(".Trash/old.txt"), "empties ticked Trash items")
check(fm.fileExists(atPath: bin.appending(path: "Proj/a").path), "moved junk can be restored")

make("Downloads/App.dmg"); make("Desktop/Tool.PKG"); make("Downloads/photos.zip"); make("Documents/Keep.dmg")
let found = engine.scan().items.filter { $0.category == .installers }
check(Set(found.map(\.name)) == ["App.dmg", "Tool.PKG"], "finds installers in Downloads and Desktop only")
let zip = JunkItem(url: home.appending(path: "Downloads/photos.zip"), category: .installers, size: 1)
check(engine.clean([zip]).failed.count == 1 && exists("Downloads/photos.zip"), "refuses other files in Downloads")
check(engine.clean(found).removed.count == 2 && !exists("Downloads/App.dmg") && exists("Documents/Keep.dmg"), "moves only the chosen installers")
make("Library/Application Support/MobileSync/Backup/abc/Info.plist"); make("Library/Application Support/MobileSync/Backup/other/x")
(["Device Name": "Test Phone"] as NSDictionary).write(to: home.appending(path: "Library/Application Support/MobileSync/Backup/abc/Info.plist"), atomically: true)
let backups = engine.scan().items.filter { $0.category == .backups }
check(backups.map(\.name) == ["Test Phone"] && !JunkCategory.backups.isJunk && !JunkCategory.installers.isJunk, "names device backups and keeps them out of Run")
let stopped = DispatchSemaphore(value: 0)
var empty = false
Task.detached {
    withUnsafeCurrentTask { $0?.cancel() }
    empty = engine.scan().items.isEmpty
    stopped.signal()
}
stopped.wait()
check(empty, "a cancelled junk scan stops")
try! fm.removeItem(at: base)
exit(failures == 0 ? 0 : 1)
