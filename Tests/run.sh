#!/bin/sh
# Runs all checks on made-up files. The Speed check also switches a made-up
# startup helper (io.github.crapnuke.selftest) off and on with the real launchctl.
cd "$(dirname "$0")/.." || exit 1
out=$(mktemp -d)
status=0
check() {
    name=$1
    shift
    echo "== $name"
    files=""
    for f in "$@"; do files="$files CrapNuke/$f.swift"; done
    swiftc -o "$out/$name" $files "Tests/$name/main.swift" && "$out/$name" || status=1
}
check Junk JunkEngine
check LargeFiles LargeFileEngine
check Uninstaller JunkEngine UninstallEngine
check SpaceMap LargeFileEngine SpaceEngine
check Duplicates LargeFileEngine DuplicateEngine
check Speed StartupEngine SystemMonitor
check Browsers JunkEngine BrowserEngine
check Leftovers JunkEngine UninstallEngine OrphanEngine
check Similar LargeFileEngine DuplicateEngine SimilarEngine PhotoLibraryEngine
check Clutter LargeFileEngine DuplicateEngine SimilarEngine PhotoLibraryEngine ClutterEngine
rm -rf "$out"
[ $status -eq 0 ] && echo "All checks passed." || echo "Some checks FAILED."
exit $status
