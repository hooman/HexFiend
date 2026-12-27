#!/bin/bash
# Builds the documentation as a website, and fails if a link or an image is missing.
#
# Usage: Scripts/docs.sh <output folder>
#
# On Linux, this leaves out the module `HexFiend`, which needs AppKit.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$1
graphs=.build/symbol-graphs
mkdir -p "$graphs" "$out"

docc=docc
modules="HexFiendCore HexFiendTemplates"
if [ "$(uname)" = Darwin ]; then
    docc="xcrun docc"
    modules="$modules HexFiend"
fi

# Symbol graphs only appear for modules that are compiled, so keep the ones from last time.
for module in $modules; do
    swift build --quiet --scratch-path .build/docs --target "$module" \
        -Xswiftc -emit-symbol-graph -Xswiftc -emit-symbol-graph-dir -Xswiftc "$graphs"
done

convert() {
    local catalog=$1 name=$2
    shift 2
    $docc convert "$catalog" --output-path "$out/$name" --warnings-as-errors --transform-for-static-hosting \
        --hosting-base-path "HexFiend/$name" "$@"
}

for module in $modules; do
    mkdir -p "$graphs/$module"
    cp "$graphs/$module.symbols.json" "$graphs/$module/"
    lower=$(echo "$module" | tr '[:upper:]' '[:lower:]')
    convert "Sources/$module/$module.docc" "$lower" --additional-symbol-graph-dir "$graphs/$module" \
        --fallback-display-name "$module" --fallback-bundle-identifier "io.github.hooman.$module"
done
convert docs/Manual.docc manual --fallback-display-name "Hex Fiend" --fallback-bundle-identifier io.github.hooman.manual

cat > "$out/index.html" <<'HTML'
<!DOCTYPE html><meta charset="utf-8"><title>Hex Fiend</title>
<meta http-equiv="refresh" content="0; url=manual/documentation/manual">
<a href="manual/documentation/manual">The manual of Hex Fiend</a>
HTML
