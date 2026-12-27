#!/bin/bash
# Feeds the libraries with inputs that a fuzzer makes up, to find those that crash, hang or give a wrong result.
#
# Usage: Scripts/fuzz.sh [seconds for each target, 60] [target ...]
#        Scripts/fuzz.sh 0 <target> <file>     Repeats one input, such as a crash that was found
#
# The targets are in Fuzzing/Sources/Fuzz/Targets.swift. Inputs that reach new code collect in Fuzzing/.build/corpus, so the
# next run goes on from there; what crashes is written to Fuzzing/.build/crashes. For Linux: Xcode has no libFuzzer.
set -euo pipefail
cd "$(dirname "$0")/.."
seconds=${1:-60}
shift || true
build=Fuzzing/.build
mkdir -p "$build/crashes"

swift build --quiet --package-path Fuzzing -c release --product Fuzz -Xswiftc -sanitize=fuzzer,address
swiftc -use-ld=lld -sanitize=fuzzer,address "$build/release/libFuzz.a" -o "$build/fuzz"

export FUZZ_TEMPLATES="$PWD/Templates"
# The search for leaks does not recognize Swift's pointers, which can have marks in their unused bits, so it reports every
# table that lives as long as the program (Swift 6.3, December 2026). The limit for memory finds leaks that matter.
export ASAN_OPTIONS=detect_leaks=0
if [ "$seconds" = 0 ]; then
    FUZZ_TARGET=$1 exec "$build/fuzz" "$2"
fi

[ $# -gt 0 ] || set -- inflate rope bytes regex text values comparison script file
fuzz() {
    mkdir -p "$build/corpus/$1"
    # Real scripts and pictures to begin with. Whatever is found is written to the first folder, never to these.
    local seeds=()
    case $1 in
        script) seeds=(Templates/*/) ;;
        file) seeds=(docs/images) ;;
    esac
    # The limits: 64 KB and 10 seconds for one input, 2 GB of memory in all.
    if FUZZ_TARGET=$1 "$build/fuzz" -max_total_time="$seconds" -max_len=65536 -timeout=10 -rss_limit_mb=2048 -print_final_stats=1 \
        -artifact_prefix="$build/crashes/$1-" "$build/corpus/$1" ${seeds[@]+"${seeds[@]}"} > "$build/$1.log" 2>&1
    then
        echo "✔ $1: $(sed -n 's/^stat::number_of_executed_units: *//p' "$build/$1.log") inputs"
    else
        echo "✘ $1:"
        grep -E "Fatal error|ERROR:|SUMMARY|Test unit written" "$build/$1.log" || tail -5 "$build/$1.log"
        return 1
    fi
}

# As many at a time as there are processors.
failures=0
for target in "$@"; do
    while [ "$(jobs -rp | wc -l)" -ge "$(getconf _NPROCESSORS_ONLN)" ]; do wait -n || failures=$((failures + 1)); done
    fuzz "$target" &
done
while [ -n "$(jobs -p)" ]; do wait -n || failures=$((failures + 1)); done
exit $((failures > 0))
