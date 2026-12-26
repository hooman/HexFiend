#!/bin/bash
# Starts the app, opens a few things, and takes pictures of its windows for the documentation.
# Also a test that the finished app starts and works, which is why CI runs it.
#
# Usage: Scripts/screenshots.sh "path/to/Hex Fiend.app" <output folder>
set -euo pipefail
app=$1
out=$2
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
mkdir -p "$out"

# Prints the window numbers of the app, the one in front first.
cat > "$work/windows.swift" <<'SWIFT'
import CoreGraphics
let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
for window in all ?? [] where window[kCGWindowOwnerName as String] as? String == "Hex Fiend" {
    guard window[kCGWindowLayer as String] as? Int == 0, let number = window[kCGWindowNumber as String] else { continue }
    print(number)
}
SWIFT
swiftc -o "$work/windows" "$work/windows.swift"

picture() {
    sleep 3
    local window
    window=$("$work/windows" | sed -n 1p)
    [ -n "$window" ] || { echo "$1: there is no window"; return 1; }
    screencapture -x -o -l "$window" "$out/$1.png"
    echo "$1: $(sips -g pixelWidth -g pixelHeight "$out/$1.png" | tail -2 | tr -s ' \n' ' ')"
}

keys() { osascript -e "tell application \"System Events\" to $1"; }

cp "$root/docs/images/icon.png" "$work/icon.png"
# The same picture with some bytes changed, some removed, and some added.
{ head -c 60 "$work/icon.png"; printf 'inserted'; head -c 300 "$work/icon.png" | tail -c 240 | LC_ALL=C tr '\000-\017' '\020-\037'; tail -c +320 "$work/icon.png"; } > "$work/changed.png"

open -a "$app" "hexfiend://open?path=$work/icon.png&offset=16&length=8&template=Images/PNG.tcl&panel=template"
sleep 5
pgrep -x "Hex Fiend" > /dev/null || { echo "The app is not running."; exit 1; }
picture app
open -a "$app" "hexfiend://open?path=$work/icon.png&offset=16&length=8&panel=data"
picture data
open -a "$app" "hexfiend://compare?left=$work/icon.png&right=$work/changed.png"
sleep 1
picture compare
# These need a permission that not every Mac gives to a script.
if keys 'keystroke "w" using command down' 2> /dev/null; then
    sleep 1
    keys 'keystroke "f" using command down'
    sleep 1
    keys 'keystroke "IDAT"'
    picture find
    keys 'keystroke "," using command down'
    picture settings
fi
pgrep -x "Hex Fiend" > /dev/null && echo "still running"
pkill -x "Hex Fiend"
