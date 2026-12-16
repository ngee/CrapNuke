import Foundation

let fm = FileManager.default
let base = fm.temporaryDirectory.appending(path: "crapnuke-un-\(UUID().uuidString)")
let home = base.appending(path: "home"), bin = base.appending(path: "bin"), appsDir = base.appending(path: "Applications")
func write(_ url: URL) {
    try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! Data(repeating: 1, count: 4096).write(to: url)
}
func makeApp(_ name: String, _ id: String) {
    let plist = appsDir.appending(path: "\(name).app/Contents/Info.plist")
    try! fm.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
    (["CFBundleIdentifier": id] as NSDictionary).write(to: plist, atomically: true)
}
func lib(_ p: String) -> URL { home.appending(path: "Library/" + p) }
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { failures += 1 } }

makeApp("Demo", "com.example.demo"); makeApp("Safari", "com.apple.Safari")
write(lib("Caches/com.example.demo/a")); write(lib("Preferences/com.example.demo.plist"))
write(lib("Caches/com.example.demo.helper/a")); write(lib("Application Support/Demo/a"))
try! fm.createDirectory(at: bin, withIntermediateDirectories: true)

var engine = UninstallEngine()
engine.home = home
engine.appFolders = [appsDir]
var n = 0
engine.moveToTrash = { n += 1; try fm.moveItem(at: $0, to: bin.appending(path: "\(n)")) }

let apps = engine.apps()
check(apps.map(\.name) == ["Demo"], "lists apps without Apple's")
let demo = apps[0]
let parts = engine.parts(of: demo)
check(parts.count == 3 && parts[0].isApp, "matches leftovers by exact ID only")

var blocked = engine
blocked.moveToTrash = { _ in throw CocoaError(.fileWriteNoPermission) }
var tries = blocked.uninstall(demo, parts: parts)
check(tries.removed.isEmpty && tries.failed.count == 3, "keeps data if the app cannot be moved")

let outside = AppPart(url: lib("Application Support/Demo"), size: 1, isApp: false)
check(engine.uninstall(demo, parts: [outside]).failed.count == 1 && fm.fileExists(atPath: outside.url.path), "refuses unmatched items")

tries = engine.uninstall(demo, parts: parts)
check(tries.removed.count == 3 && !fm.fileExists(atPath: demo.url.path), "moves app and leftovers")
check(fm.fileExists(atPath: lib("Caches/com.example.demo.helper/a").path), "leaves similar names alone")

makeApp("Two", "com.example.two"); makeApp("Two copy", "com.example.two"); write(lib("Caches/com.example.two/a"))
check(engine.parts(of: engine.apps()[0]).count == 1, "keeps data shared by a second copy")
try! fm.removeItem(at: base)
exit(failures == 0 ? 0 : 1)
