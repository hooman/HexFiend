#!/bin/bash
# Starts the app, uses it a little, and takes pictures and short animations of its windows for the documentation.
# Also a test that the finished app starts, edits and saves, which is why CI runs it.
#
# Usage: Scripts/screenshots.sh "path/to/Hex Fiend.app" <output folder> [arguments for the app]
# With arguments, the app speaks another language: -AppleLanguages "(de)" for one that it has, or, to find texts that are
# cut off or cannot be translated, -NSDoubleLocalizedStrings YES.
# It begins with the usual settings, and gives you back yours at the end.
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
swiftc -o "$work/animate" "$root/Scripts/animate.swift"

# Braces around a name before “”: bash may take the first byte of the sign for a part of the name.
fail() { echo "error: $1"; exit 1; }

dark_mode() {
    osascript -e "tell application \"System Events\" to tell appearance preferences to set dark mode to $1" > /dev/null
}

# On a Mac that was just set up, another app can be in front for a while, and would get the keys.
in_front() {
    local process='tell application "System Events" to tell process "Hex Fiend"'
    for _ in $(seq 30); do
        [ "$(osascript -e "$process to get frontmost" 2> /dev/null)" != true ] || return 0
        osascript -e "$process to set frontmost to true" > /dev/null 2>&1 || true
        sleep 1
    done
    fail "The app does not come to the front."
}
keys() { in_front; osascript -e "tell application \"System Events\" to $1"; sleep 1; }
link() { open -a "$app" "hexfiend://$1"; sleep 2; in_front; }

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
        exit 0
    fi
    fail "The app shows no window."
}

last=
picture() {
    sleep 2
    screencapture -x -o -l "$("$work/window")" "$out/$1.png"
    [ -z "$last" ] || ! cmp -s "$out/$last.png" "$out/$1.png" || fail "Nothing has changed between “${last}” and “${1}”."
    last=$1
    echo "$1: $(sips -g pixelWidth -g pixelHeight "$out/$1.png" | tail -2 | tr -s ' \n' ' ')"
}

# An animation is made of one picture for each step, so that every run shows the same, however slow the Mac is.
# step <seconds> <keys> <text>
step() {
    local shot
    shot=$(mktemp "$work/step.XXXXXX")
    screencapture -x -o -t png -l "$("$work/window")" "$shot"
    printf '%s\t%s\t%s\t%s\n' "$shot" "$1" "$2" "$3" >> "$work/steps"
}
animation() { "$work/animate" "$work/steps" "$out/$1.gif"; rm "$work/steps"; }

# Types a word, with a step for each letter.
word() {
    local text=$1 i
    for i in $(seq ${#text}); do
        keys "keystroke \"${text:i-1:1}\""
        step 0.25 "" "$2"
    done
}

resize() {
    osascript -e "tell application \"System Events\" to tell process \"Hex Fiend\" to set size of window 1 to {$1, $2}"
    sleep 1
}

# menu <menu> <submenu> <item>
menu() {
    osascript -e "tell application \"System Events\" to tell process \"Hex Fiend\" to click menu item \"$3\" of menu 1 of \
        menu item \"$2\" of menu 1 of menu bar item \"$1\" of menu bar 1" > /dev/null
    sleep 1
}

expect() { [ "$(cat "$work/note.txt")" = "$1" ] || fail "The file should say “${1}” but says “$(cat "$work/note.txt")”."; }

echo 'import AppKit; _ = NSWorkspace.shared.icon(forFile: CommandLine.arguments[1]).size' > "$work/icons.swift"
swiftc -o "$work/icons" "$work/icons.swift"
[ -z "${CI:-}" ] || swift "$work/sharp.swift" || true

# Typing, saving, and undoing what was saved.
# The app must not be in use, and must not open the windows of last time, or somebody's documents end up in the pictures.
! pgrep -x "Hex Fiend" > /dev/null || fail "Hex Fiend is running. Quit it first."
domain=$(defaults read "$(cd "$app" && pwd)/Contents/Info" CFBundleIdentifier)
defaults export "$domain" "$work/settings.plist"
defaults delete "$domain" 2> /dev/null || true
restore() {
    pkill -x "Hex Fiend" && sleep 1
    defaults delete "$domain" 2> /dev/null || true
    defaults import "$domain" "$work/settings.plist"
    [ -z "${was_dark:-}" ] || dark_mode "$was_dark"
}
# Whatever this Mac uses, it gets back at the end, also if something fails.
trap restore EXIT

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

# A file takes the place of a blank document that nobody has used. So closing the file leaves nothing.
keys 'keystroke "n" using command down'
open -a "$app" "$work/note.txt"
sleep 2
keys 'keystroke "w" using command down'
count=$(osascript -e 'tell application "System Events" to tell process "Hex Fiend" to count windows')
[ "$count" = 0 ] || fail "A file opened beside the blank window and not in it."
echo "A file opens in the blank window."

if [ $# = 0 ]; then  # or the menu has another name
    recent='menu items of menu "File" of menu bar item "File" of menu bar 1 whose name is "Open Recent"'
    count=$(osascript -e "tell application \"System Events\" to tell process \"Hex Fiend\" to count ($recent)")
    [ "$count" = 1 ] || fail "The File menu should have “Open Recent” once but has it $count times."
fi

was_dark=$(osascript -e 'tell application "System Events" to tell appearance preferences to get dark mode')
dark_mode false

cp "$root/docs/images/icon.png" "$work/icon.png"
# Another copy, for what must not show the bookmarks of the first.
cp "$work/icon.png" "$work/picture.png"
# Two versions of a text, with something added, something changed, and something removed.
cat > "$work/before.txt" <<'TEXT'
Bread for two days

500 g flour
350 ml water
10 g salt
1 tsp yeast

Mix, and let it rest for 12 hours.
Bake for 45 minutes at 230 degrees.
Do not cut it while it is hot!
TEXT
sed -e 's/^500 g flour/500 g wheat flour/' -e 's/45 minutes/50 minutes/' -e 's/ while it is hot//' \
    "$work/before.txt" > "$work/after.txt"

link "open?path=$work/icon.png&offset=16&length=8&template=Images/PNG.tcl&panel=template"
picture app
link "open?path=$work/icon.png&offset=16&length=8&panel=data"
picture data
keys 'keystroke "f" using {command down, option down}'
keys 'keystroke "IDAT"'
picture replace
keys 'key code 53'
link "open?path=$work/icon.png&offset=37&length=4"
keys 'keystroke "d" using command down'
link "open?path=$work/icon.png&offset=130&length=4&panel=bookmarks"
keys 'keystroke "d" using command down'
picture bookmarks
if [ $# = 0 ]; then
    menu View "Color Bytes" "By Kind"
    link "open?path=$work/icon.png&offset=0&panel=data"
    picture colors
    menu View "Color Bytes" "None"
fi
keys 'keystroke "," using command down'
picture settings
keys 'keystroke "w" using command down'
keys 'keystroke "s" using command down'  # The bookmarks can be undone, so they count as a change.
keys 'keystroke "w" using command down'

# Animations. The windows are smaller here, so that the text can be read on a page.
printf 'Dear reader,\nthis is a letter.\n' > "$work/letter.txt"
link "open?path=$work/letter.txt&offset=0&panel=data"
resize 860 460
step 2 "" "A letter, and the bytes that it is made of"
keys 'key code 48'
step 1.5 "Tab" "Go from the bytes to the text"
for _ in 1 2 3 4 5; do keys 'key code 124'; done
step 1.5 "→" "Move to the right place"
word "kind " "Type. What is new is red until you save"
step 1.5 "" "Type. What is new is red until you save"
keys 'keystroke "s" using command down'
step 2 "⌘S" "Save when you are ready"
keys 'keystroke "z" using command down'
step 2.5 "⌘Z" "Undo works even after saving"
keys 'keystroke "s" using command down'
keys 'keystroke "w" using command down'
animation editing

link "open?path=$work/picture.png&offset=0&panel=data"
resize 860 460
step 1.5 "" "Where in this picture is the image data?"
keys 'keystroke "f" using command down'
step 1 "⌘F" "Open the bar for finding"
word "IDAT" "All matches light up while you type"
step 1.5 "" "All matches light up while you type"
keys 'key code 36'
step 1.5 "Return" "Go to the first match"
keys 'key code 36'
step 1.5 "Return" "And to the next"
keys 'keystroke "4" using command down'
step 2.5 "⌘4" "See them all in a list"
keys 'key code 53'
animation finding

link "open?path=$work/picture.png&offset=0&panel=data"
step 1.5 "" "How does this file end?"
keys 'keystroke "l" using command down'
step 1 "⌘L" "Ask for a place"
keys 'keystroke "end-0x20"'
step 2 "" "Type a number, or a small calculation"
keys 'key code 36'
step 2.5 "Return" "There it is: 32 bytes before the end"
animation going

link "open?path=$work/picture.png&offset=12&template=Images/PNG.tcl&panel=template"
step 2 "" "A template names every part of the file"
for text in "These four bytes are the width" "The next four are the height" "Then come the bits for each color"; do
    keys 'key code 124 using option down'
    step 2 "⌥→" "$text"
done
animation templates
keys 'keystroke "w" using command down'

link "compare?left=$work/before.txt&right=$work/after.txt"
resize 1100 400
picture compare
resize 1000 460
step 2 "" "Two versions of a recipe, side by side"
for text in "Something was added" "Something was changed" "Something was removed"; do
    keys 'keystroke "]" using command down'
    step 2 "⌘]" "$text"
done
animation comparing
keys 'keystroke "w" using command down'

dark_mode true
link "open?path=$work/picture.png&offset=16&length=8&panel=template"
resize 960 620
picture dark
pgrep -x "Hex Fiend" > /dev/null || fail "The app has quit."
