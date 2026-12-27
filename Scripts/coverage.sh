#!/bin/bash
# Runs the tests and says how many lines of the libraries and of the tool they reach.
#
# Usage: Scripts/coverage.sh [file for the badge]
#
# With a file, also writes the number the way that the badge in the README wants it (https://shields.io/badges/endpoint-badge).
# `SWIFT_FLAGS` holds more options for `swift test`. The app is not part of it: CI tries that by using it. On Linux, the view is
# missing as well.
set -euo pipefail
cd "$(dirname "$0")/.."
llvm=
[ "$(uname)" != Darwin ] || llvm=xcrun

log=.build/tests.log
mkdir -p .build
code=0
limit=${TEST_MINUTES:-12}
# shellcheck disable=SC2086  # several options, so without quotes
swift test --enable-code-coverage ${SWIFT_FLAGS:-} > "$log" 2>&1 &
job=$!
# A test that waits for ever would keep CI waiting for hours, and leave nothing to read.
SECONDS=0
while kill -0 $job 2> /dev/null; do
    if [ $SECONDS -gt $((limit * 60)) ]; then
        echo "The tests hang: stopped after $limit minutes. These have started and not finished:"
        comm -23 <(grep -vE '^◇ Test (case |run )' "$log" | sed -n 's/^◇ Test \(.*\) started\.$/\1/p' | sort) \
            <(sed -nE 's/^(✔|✘) Test (.*) (passed|failed) after .*/\2/p' "$log" | sed -E 's/ with [0-9]+ test cases?$//' | sort)
        process=$(pgrep -f HexFiendPackageTests | tail -1)
        [ -z "$llvm" ] || sample "$process" 2 | grep -v "^ *$" | head -200
        pkill -f HexFiendPackageTests || true
        sleep 2
        kill $job 2> /dev/null || true
        break
    fi
    sleep 1
done
wait $job || code=$?
grep -E "Test run with|✘|error:|warning:" "$log" || true
# If a test stops the main run loop, as the event loop of AppKit does, the process exits halfway and Swift calls that a success
# (6.3, December 2026). Only the last line proves that all tests have run.
if [ $code != 0 ] || ! grep -q "Test run with .* passed" "$log"; then
    echo "The tests failed or did not run to the end (exit code $code). The last lines:"
    tail -30 "$log"
    exit 1
fi
folder=$(dirname "$(swift test --show-codecov-path)")
# The tests start the tool as a program of its own. Swift's report leaves that out, although the counts are there.
tests=.build/debug/HexFiendPackageTests.xctest
[ ! -d "$tests" ] || tests=$tests/Contents/MacOS/HexFiendPackageTests  # a bundle on the Mac, a file on Linux
report() {
    $llvm llvm-cov "$1" "$tests" -object .build/debug/hexf -instr-profile "$folder/default.profdata" \
        -ignore-filename-regex '(/Tests/|\.build/|derived)' "${@:2}"
}
report report | awk '/^Filename|^TOTAL/ || /\.swift/ { printf "%-60s %7s %7s %8s\n", $1, $8, $9, $10 }'

percent=$(report export -summary-only | python3 -c \
    'import json, sys; print(round(json.load(sys.stdin)["data"][0]["totals"]["lines"]["percent"], 1))')
echo "Coverage: $percent%"
if [ $# -gt 0 ]; then
    mkdir -p "$(dirname "$1")"
    color=$(python3 -c 'import sys; p = float(sys.argv[1]); print("brightgreen" if p >= 90 else "green" if p >= 80 else "yellow")' \
        "$percent")
    echo "{\"schemaVersion\": 1, \"label\": \"coverage\", \"message\": \"$percent%\", \"color\": \"$color\"}" > "$1"
fi
