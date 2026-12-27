#!/bin/bash
# Brings the string catalogs up to date with the source: new texts come in, and texts that nobody uses any more go out or, if
# they have translations, are marked as stale. Xcode does the same when you build there.
#
# Usage: Scripts/strings.sh <derived data folder of a build of the app>
set -euo pipefail
build=$1
cd "$(dirname "$0")/.."

# The compiler writes the texts of each source file next to its object file.
sync() {
    local catalog=$1 target=$2 found=()
    while IFS= read -r file; do found+=(--stringsdata "$file"); done < <(
        find "$build/Build/Intermediates.noindex/HexFiend.build" -path "*/$target.build/Objects-normal/*.stringsdata"
    )
    [ ${#found[@]} -gt 0 ] || { echo "error: There are no texts of $target in $build."; exit 1; }
    xcrun xcstringstool sync "$catalog" "${found[@]}"
}

sync App/Resources/Localizable.xcstrings "Hex Fiend"
sync App/Resources/AppShortcuts.xcstrings "Hex Fiend"
sync Sources/HexFiend/Localizable.xcstrings HexFiend
