import Foundation

let fm = FileManager.default
let base = fm.temporaryDirectory.appending(path: "crapnuke-web-\(UUID().uuidString)")
let home = base.appending(path: "home"), bin = base.appending(path: "bin")
func make(_ path: String) {
    let url = home.appending(path: path)
    try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! Data(repeating: 1, count: 4096).write(to: url)
}
func exists(_ p: String) -> Bool { fm.fileExists(atPath: home.appending(path: p).path) }
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { failures += 1 } }

let chrome = "Library/Application Support/Google/Chrome/Default/"
let fox = "Library/Application Support/Firefox/Profiles/x.default/"
for f in ["History", "Cookies", "Bookmarks", "Login Data"] { make(chrome + f) }
make(fox + "places.sqlite"); make(fox + "cookies.sqlite")
try! fm.createDirectory(at: bin, withIntermediateDirectories: true)

var engine = BrowserEngine()
engine.home = home
engine.isRunning = { _ in true }
var n = 0
engine.moveToTrash = { n += 1; try fm.moveItem(at: $0, to: bin.appending(path: "\(n)")) }

let items = engine.scan().items
check(Set(items.map(\.id)) == ["Google ChromeHistory", "Google ChromeCookies", "FirefoxCookies"], "finds history and cookies")
check(engine.clean(items).removed.isEmpty && exists(chrome + "History"), "leaves an open browser alone")
engine.isRunning = { _ in false }
check(engine.clean(items).removed.count == 3 && !exists(chrome + "History") && !exists(chrome + "Cookies"), "removes the chosen data")
check(exists(chrome + "Bookmarks") && exists(chrome + "Login Data") && exists(fox + "places.sqlite"), "keeps bookmarks and passwords")
try! fm.removeItem(at: base)
exit(failures == 0 ? 0 : 1)
