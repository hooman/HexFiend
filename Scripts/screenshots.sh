#!/bin/bash
# Starts the app, uses it a little, and takes pictures of its windows for the documentation.
# Also a test that the finished app starts, edits and saves, which is why CI runs it.
#
# Usage: Scripts/screenshots.sh "path/to/Hex Fiend.app" <output folder> [arguments for the app]
# With arguments, the app speaks another language: -AppleLanguages "(de)" for one that it has, or, to find texts that are
# cut off or cannot be translated, -NSDoubleLocalizedStrings YES.
# The script that runs it needs permission to control the computer and to record the screen.
set -euo pipefail
app=$1
out=$2
shift 2
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
mkdir -p "$out"

# Prints the number of the front window of the app.
cat > "$work/window.swift" <<'SWIFT'
import CoreGraphics
let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
let front = all?.first {
    $0[kCGWindowOwnerName as String] as? String == "Hex Fiend" && $0[kCGWindowLayer as String] as? Int == 0
}
if let number = front?[kCGWindowNumber as String] { print(number) }
SWIFT
# Switches to a sharper mode of the screen, if it has one.
cat > "$work/sharp.swift" <<'SWIFT'
import CoreGraphics
let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
let modes = CGDisplayCopyAllDisplayModes(CGMainDisplayID(), options) as? [CGDisplayMode] ?? []
let sharp = modes.filter { $0.pixelWidth == $0.width * 2 && $0.width >= 1100 }.min { $0.width < $1.width }
if let sharp { print("sharp:", sharp.width, sharp.height, CGDisplaySetDisplayMode(CGMainDisplayID(), sharp, nil).rawValue) }
SWIFT
swiftc -o "$work/window" "$work/window.swift"

fail() { echo "error: $1"; exit 1; }

dark_mode() {
    osascript -e "tell application \"System Events\" to tell appearance preferences to set dark mode to $1" > /dev/null
}
keys() { osascript -e "tell application \"System Events\" to $1"; sleep 1; }
link() { open -a "$app" "hexfiend://$1"; sleep 2; }

# Whether the system hands out icons of files. On a virtual Mac that was just set up, that can take minutes (macOS 26.7,
# December 2026), and every app, TextEdit included, waits for it before it shows a window with a file. Starting the service
# again does not help: it begins from the start.
has_icons() {
    "$work/icons" "$work/note.txt" &
    local request=$!
    for _ in $(seq 10); do kill -0 $request 2> /dev/null || return 0; sleep 1; done
    kill $request
    return 1
}

wait_for_window() {
    for _ in $(seq "$([ -z "${CI:-}" ] && echo 30 || echo 300)"); do
        [ -z "$("$work/window")" ] || return 0
        sleep 1
    done
    if [ -n "${CI:-}" ] && ! has_icons; then
        echo "::warning::This Mac has no icons for files after 5 minutes, so no app can show one. The app was not tried."
        pkill -x "Hex Fiend"
        exit 0
    fi
    fail "The app shows no window."
}

picture() {
    sleep 2
    screencapture -x -o -l "$("$work/window")" "$out/$1.png"
    echo "$1: $(sips -g pixelWidth -g pixelHeight "$out/$1.png" | tail -2 | tr -s ' \n' ' ')"
}

expect() { [ "$(cat "$work/note.txt")" = "$1" ] || fail "The file should say “$1” but says “$(cat "$work/note.txt")”."; }

echo 'import AppKit; _ = NSWorkspace.shared.icon(forFile: CommandLine.arguments[1]).size' > "$work/icons.swift"
swiftc -o "$work/icons" "$work/icons.swift"
[ -z "${CI:-}" ] || swift "$work/sharp.swift" || true

# Typing, saving, and undoing what was saved.
# The app must not be in use, and must not open the windows of last time, or somebody's documents end up in the pictures.
! pgrep -x "Hex Fiend" > /dev/null || fail "Hex Fiend is running. Quit it first."
printf 'Hello' > "$work/note.txt"
open -a "$app" "$work/note.txt" --args -ApplePersistenceIgnoreState YES "$@"
wait_for_window
sleep 3
keys 'keystroke "4a"'
expect 'Hello'
keys 'keystroke "s" using command down'
expect 'JHello'
keys 'keystroke "z" using command down'
keys 'keystroke "s" using command down'
expect 'Hello'
keys 'keystroke "w" using command down'
echo "Editing and saving work."

if [ $# = 0 ]; then  # or the menu has another name
    recent='menu items of menu "File" of menu bar item "File" of menu bar 1 whose name is "Open Recent"'
    count=$(osascript -e "tell application \"System Events\" to tell process \"Hex Fiend\" to count ($recent)")
    [ "$count" = 1 ] || fail "The File menu should have “Open Recent” once but has it $count times."
fi

# Whatever this Mac uses, it gets back at the end, also if something fails.
was_dark=$(osascript -e 'tell application "System Events" to tell appearance preferences to get dark mode')
trap 'dark_mode "$was_dark"' EXIT
dark_mode false

cp "$root/docs/images/icon.png" "$work/icon.png"
# The same picture with some bytes changed, some removed, and some added.
{
    head -c 60 "$work/icon.png"
    printf 'inserted'
    head -c 300 "$work/icon.png" | tail -c 240 | LC_ALL=C tr '\000-\017' '\020-\037'
    tail -c +320 "$work/icon.png"
} > "$work/changed.png"

link "open?path=$work/icon.png&offset=16&length=8&template=Images/PNG.tcl&panel=template"
picture app
link "open?path=$work/icon.png&offset=16&length=8&panel=data"
picture data
keys 'keystroke "f" using command down'
keys 'keystroke "IDAT"'
picture find
keys 'key code 53'
link "open?path=$work/icon.png&offset=37&length=4"
keys 'keystroke "d" using command down'
link "open?path=$work/icon.png&offset=130&length=4&panel=bookmarks"
keys 'keystroke "d" using command down'
picture bookmarks
keys 'keystroke "," using command down'
picture settings
keys 'keystroke "w" using command down'
link "compare?left=$work/icon.png&right=$work/changed.png"
picture compare
keys 'keystroke "w" using command down'
dark_mode true
link "open?path=$work/icon.png&offset=16&length=8&panel=template"
picture dark
pgrep -x "Hex Fiend" > /dev/null || fail "The app has quit."
pkill -x "Hex Fiend"
