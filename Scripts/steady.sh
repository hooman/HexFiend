#!/bin/bash
# Checks that nothing in the app's windows moves without a reason (docs/decisions/0017-steady-windows.md).
#
# Usage: Scripts/steady.sh
#
# Builds the app's source with the checks in Tests/Windows instead of its own start. The result is an app with another
# identifier, so it does not touch anybody's settings, and its windows cannot be seen. The parts mostly wait for windows
# to come to rest, so they run at the same time, as many as the machine can take. It takes about a minute after the
# first time.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
work=.build/steady
mkdir -p "$work/Sources/Steady"
rsync -a --delete --exclude main.swift App/Sources/ "$work/Sources/Steady/"
cp Tests/Windows/*.swift "$work/Sources/Steady/"
cat > "$work/Package.swift" << END
// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "Steady", platforms: [.macOS(.v26)], dependencies: [.package(name: "HexFiend", path: "$root")],
    targets: [
        .executableTarget(
            name: "Steady",
            dependencies: ["HexFiendCore", "HexFiend", "HexFiendModels", "HexFiendTemplates"].map {
                .product(name: \$0, package: "HexFiend")
            },
            swiftSettings: [.defaultIsolation(MainActor.self), .enableUpcomingFeature("ExistentialAny")])
    ])
END
swift build --package-path "$work" 2>&1 | grep -E "error|Compiling|Build" | tail -20

contents=$work/Steady.app/Contents
rm -rf "$work/Steady.app"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp "$work/.build/debug/Steady" "$contents/MacOS/"
cp -R "$work"/.build/debug/*.bundle "$contents/Resources/"
# NSDocumentController finds the class for a file here.
cat > "$contents/Info.plist" << END
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.hooman.HexFiend.steady</string>
<key>CFBundleExecutable</key><string>Steady</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>File</string>
<key>CFBundleTypeRole</key><string>Editor</string>
<key>LSHandlerRank</key><string>None</string>
<key>LSItemContentTypes</key><array><string>public.data</string></array>
<key>NSDocumentClass</key><string>Steady.Document</string>
</dict></array>
</dict></plist>
END

# Each part is an app with its own identifier, or they would change each other's settings.
identifier=io.github.hooman.HexFiend.steady
parts=()
while read -r part; do parts+=("$part"); done < <("$contents/MacOS/Steady" 2> /dev/null)
[ ${#parts[@]} -gt 0 ] || { echo "The checks do not say which parts they have."; exit 1; }
jobs=()
# A small machine, such as GitHub's with three cores, would only get slower with all of them at once, and the checks measure time.
most=$(($(sysctl -n hw.ncpu) > 8 ? 8 : 3))
for part in "${parts[@]}"; do
    while [ "$(jobs -rp | wc -l)" -ge "$most" ]; do sleep 0.2; done
    app=$work/$part.app
    rm -rf "$app"
    cp -R "$work/Steady.app" "$app"
    plutil -replace CFBundleIdentifier -string "$identifier.$part" "$app/Contents/Info.plist"
    defaults delete "$identifier.$part" 2> /dev/null || true
    STEADY_PART=$part "$app/Contents/MacOS/Steady" > "$work/$part.txt" 2> "$work/$part-log.txt" &
    jobs+=($!)
done
code=0
for index in "${!parts[@]}"; do
    wait "${jobs[$index]}" || code=1
    cat "$work/${parts[$index]}.txt"
    # A part that ends early must not look like one without faults.
    tail -1 "$work/${parts[$index]}.txt" | grep -q "checks passed" || { echo "${parts[$index]} did not come to its end."; code=1; }
    defaults delete "$identifier.${parts[$index]}" 2> /dev/null || true
done
exit $code
