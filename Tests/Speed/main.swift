import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { failures += 1 } }
let dir = FileManager.default.temporaryDirectory.appending(path: "crapnuke-speed-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let label = "io.github.crapnuke.selftest"
(["Label": label, "Program": "/usr/bin/true"] as NSDictionary).write(to: dir.appending(path: "a.plist"), atomically: true)
(["Label": "com.apple.fake"] as NSDictionary).write(to: dir.appending(path: "b.plist"), atomically: true)

// The real launchctl, with a made-up helper that is never loaded.
var engine = StartupEngine()
engine.folder = dir
check(engine.helpers().map(\.label) == [label], "lists helpers without Apple's")
check(engine.set(label, enabled: false) && engine.helpers().first?.enabled == false, "switches a helper off")
check(engine.set(label, enabled: true) && engine.helpers().first?.enabled == true, "switches it back on")
check(!engine.set("com.other.unknown", enabled: false), "refuses unknown helpers")
check(FileManager.default.fileExists(atPath: dir.appending(path: "a.plist").path), "deletes nothing")

var monitor = SystemMonitor()
_ = monitor.read()
Thread.sleep(forTimeInterval: 1)
let s = monitor.read()
check(s.cpu > 0 && s.cpu <= 1 && s.memory > 0 && s.memory <= 1 && s.disk > 0 && s.disk <= 1, "monitor readings are plausible")
try! FileManager.default.removeItem(at: dir)
exit(failures == 0 ? 0 : 1)
