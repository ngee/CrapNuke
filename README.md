# CrapNuke

A free, open-source cleaner for macOS, written in SwiftUI.

![The Crap Scan screen, shown with made-up numbers](docs/crap-scan.png)

*Picture drawn with made-up numbers.*

## What it does

| Page | What you get |
|---|---|
| Crap Scan | One scan for junk, large files, duplicates, apps and startup helpers |
| Cleanup | App caches, logs, Xcode leftovers, old installers, iPhone backups and the Trash |
| Large Files | Files of 100 MB or more; "old" means unchanged for 3 months |
| Uninstaller | Removes an app and its leftovers; guesses at leftovers of apps already gone |
| Space Map | A ring chart of your home folder; cloud drives are optional |
| Duplicates | Exact copies of 1 MB or more; one copy always stays |
| Similar Photos | Look-alike shots in your Photos library and folders (not screenshots); one of each always stays |
| Photo Clutter | Screenshots, and on macOS 15 guesses at receipts, documents and poor shots; favorites are never listed |
| Browsers | Caches, history and cookies; bookmarks and passwords are never touched |
| Speed | Processor, memory and disk use (also in the menu bar); switch startup helpers off and on |

It does **not** scan for malware.

## Safety

- Nothing is removed without a confirmation.
- Removed files go to the Trash. The one exception: if you tick items on the
  Cleanup page under **Trash**, they are deleted for good.
- Photos removed from your Photos library go to **Recently Deleted**, and macOS
  asks you to confirm too. With iCloud Photos they leave your other devices.
- Caches and logs belonging to Apple are left alone.

This app removes files. Check what you tick, keep a backup, and use it at your
own risk.

## Install from the disk image

Download `CrapNuke-0.3.dmg` from
[Releases](https://github.com/ngee/CrapNuke/releases). It is an early version.

- It runs on **Apple Silicon Macs (M1 or newer) only**, not Intel Macs, and
  needs macOS 14 or later.
- Open it and drag **CrapNuke** onto **Applications**.
- It is not notarized by Apple, so macOS blocks it the first time. Only continue
  if you trust where you got it: open CrapNuke once, close the warning, then go
  to **System Settings > Privacy & Security** and click **Open Anyway**.

## Build it

You need macOS 14 or later and Xcode 16 or later.

1. Open `CrapNuke.xcodeproj` in Xcode.
2. Press **Run**.

Some folders are protected by macOS. CrapNuke tells you when it is blocked.

## Make the disk image

    ./make-dmg.sh

The result is in `dist/`.

## Test it

    ./Tests/run.sh

The checks work on made-up files. One of them also switches a made-up startup
helper off and on with `launchctl`.

## License

[MIT](LICENSE). Not affiliated with MacPaw or CleanMyMac.

---

Enjoy, and may your Mac be forever crap-free!

```
     \  |  /
   ──  BOOM  ──
     /  |  \     CrapNuke
    [_______]
```
