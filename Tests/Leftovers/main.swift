import Foundation

let fm = FileManager.default
let base = fm.temporaryDirectory.appending(path: "crapnuke-left-\(UUID().uuidString)")
let home = base.appending(path: "home"), bin = base.appending(path: "bin")
func make(_ path: String, daysOld: Double = 90) {
    let url = home.appending(path: "Library/" + path)
    try! fm.createDirectory(at: url, withIntermediateDirectories: true)
    try! Data(repeating: 1, count: 4096).write(to: url.appending(path: "a"))
    try! fm.setAttributes([.modificationDate: Date.now.addingTimeInterval(-daysOld * 86400)], ofItemAtPath: url.path)
}
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { failures += 1 } }

make("Caches/com.gone.app"); make("Caches/com.kept.app"); make("Caches/com.kept.other")
make("Caches/com.apple.thing"); make("Caches/com.fresh.app", daysOld: 2); make("Caches/SomeName")
make("Caches/org.found.app.helper")
try! fm.createDirectory(at: bin, withIntermediateDirectories: true)

var engine = OrphanEngine()
engine.home = home
engine.knownIDs = { ["com.kept.app"] }
engine.isInstalled = { $0 == "org.found.app" }
engine.moveToTrash = { try fm.moveItem(at: $0, to: bin.appending(path: $0.lastPathComponent)) }

let found = engine.scan()
check(found.map(\.appID) == ["com.gone.app"], "only lists what clearly has no app")
let other = Orphan(url: home.appending(path: "Library/Caches/com.kept.app"), appID: "com.kept.app", size: 1)
check(engine.clean([other]).failed.count == 1 && fm.fileExists(atPath: other.url.path), "refuses anything else")
check(engine.clean(found).removed.count == 1 && !fm.fileExists(atPath: found[0].url.path), "moves the chosen leftover")
try! fm.removeItem(at: base)
exit(failures == 0 ? 0 : 1)
