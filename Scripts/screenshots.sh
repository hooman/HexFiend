#!/bin/bash
# Starts the app, uses it a little, and takes pictures of its windows for the documentation.
# Also a test that the finished app starts, edits and saves, which is why CI runs it.
#
# Usage: Scripts/screenshots.sh "path/to/Hex Fiend.app" <output folder>
# The script that runs it needs permission to control the computer and to record the screen.
set -euo pipefail
app=$1
out=$2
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
keys() { osascript -e "tell application \"System Events\" to $1"; sleep 1; }
link() { open -a "$app" "hexfiend://$1"; sleep 2; }

wait_for_window() {
    for _ in $(seq 60); do
        [ -z "$("$work/window")" ] || return 0
        sleep 1
    done
    fail "The app shows no window."
}

picture() {
    sleep 2
    screencapture -x -o -l "$("$work/window")" "$out/$1.png"
    echo "$1: $(sips -g pixelWidth -g pixelHeight "$out/$1.png" | tail -2 | tr -s ' \n' ' ')"
}

expect() { [ "$(cat "$work/note.txt")" = "$1" ] || fail "The file should say “$1” but says “$(cat "$work/note.txt")”."; }

if [ -n "${CI:-}" ]; then
    swift "$work/sharp.swift" || true
    # On a machine that has just been set up, the service for icons may never answer, and every app with documents
    # waits for it before it shows a window. Starting the service again helps.
    echo 'import AppKit; import UniformTypeIdentifiers; print("Icons:", NSWorkspace.shared.icon(for: .data).size)' \
        > "$work/icons.swift"
    swiftc -o "$work/icons" "$work/icons.swift"
    for _ in $(seq 6); do
        "$work/icons" &
        request=$!
        for _ in $(seq 20); do kill -0 $request 2> /dev/null && sleep 1; done
        kill $request 2> /dev/null || break
        echo "The service for icons does not answer."
        sudo killall iconservicesd iconservicesagent 2> /dev/null || true
        sleep 2
    done
fi

# Typing, saving, and undoing what was saved.
printf 'Hello' > "$work/note.txt"
open -a "$app" "$work/note.txt"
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
link "open?path=$work/icon.png&offset=129&length=4&panel=bookmarks"
keys 'keystroke "d" using command down'
picture bookmarks
keys 'keystroke "," using command down'
picture settings
keys 'keystroke "w" using command down'
link "compare?left=$work/icon.png&right=$work/changed.png"
picture compare
keys 'keystroke "w" using command down'
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true'
link "open?path=$work/icon.png&offset=16&length=8&panel=template"
picture dark
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to false'
pgrep -x "Hex Fiend" > /dev/null || fail "The app has quit."
pkill -x "Hex Fiend"
