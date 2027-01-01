#!/bin/bash
# Checks that nothing in the app's windows moves without a reason (docs/decisions/0017-steady-windows.md).
#
# Usage: Scripts/steady.sh
#
# Builds the app's source with the checks in Tests/Windows instead of its own start. The result is an app with another identifier, so
# it does not touch anybody's settings, and its windows cannot be seen. It takes about a minute after the first time.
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
defaults delete io.github.hooman.HexFiend.steady 2> /dev/null || true
"$contents/MacOS/Steady" 2> "$work/log.txt"
