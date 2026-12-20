#!/usr/bin/env bash
# Copyright 2026 Heikki Hämäläinen
# SPDX-License-Identifier: Apache-2.0
# Run from the antt directory after building antt and antt-core.
set -euo pipefail

fail() { printf 'FAIL %s\n' "$*" >&2; exit 1; }
[[ "$(uname -s)/$(uname -m)" == Darwin/arm64 ]] || fail 'Use an Apple Silicon Mac in a native terminal.'
bin=$(cd "${1:-target/release}" && pwd -P)
cd "$(dirname "$0")/.."
for tool in antt antt-core; do
    [[ -x "$bin/$tool" ]] || fail "Missing $bin/$tool"
    [[ "$(lipo -archs "$bin/$tool")" == arm64 ]] || fail "$tool must be a thin arm64 executable"
done

temp=$(mktemp -d "${TMPDIR:-/tmp}/antt-smoke.XXXXXXXX")
trap 'rm -rf -- "$temp"' EXIT
export ANTT_CACHE_DIR="$temp/cache"
unset ANTT_CACHE_DEBUG
mkdir -m 700 "$ANTT_CACHE_DIR"
good=fixtures/accept/core/AClosedCallIsNoStuckTermTwin.core.antt
bad=fixtures/reject/core/AClosedCallIsNoStuckTerm.core.antt
for kernel in new proved; do
    "$bin/antt-core" --kernel "$kernel" "$good" >"$temp/positive" 2>&1 || { cat "$temp/positive" >&2; exit 1; }
    grep -Fxq "kernel: $kernel" "$temp/positive" || fail "Expected $kernel"
    grep -Fxq 'passed' "$temp/positive" || fail "Missing $kernel verdict"
    status=0
    "$bin/antt-core" --kernel "$kernel" "$bad" >"$temp/negative" 2>&1 || status=$?
    if [[ $status != 1 ]] || ! grep -Eq 'bad: .*TypeMismatch' "$temp/negative"; then
        cat "$temp/negative" >&2
        fail "$kernel must refuse the bad definition with TypeMismatch and exit 1"
    fi
    echo "PASS $kernel accepted the valid fixture and rejected the invalid one"
done

status=0
"$bin/antt-core" --process-memory 1MiB "$good" >"$temp/limit" 2>&1 || status=$?
if [[ $status != 3 ]] || ! grep -Fq 'stopped: the process holds over 1 MiB' "$temp/limit"; then
    cat "$temp/limit" >&2
    fail 'Expected the checker to stop at the process memory limit'
fi
echo 'PASS process memory limit stopped the checker with status 3'

cd fixtures/surface/libraries/incr
"$bin/antt" check src/Base.antt >"$temp/cold" 2>&1
"$bin/antt" check src/Base.antt >"$temp/warm" 2>&1
"$bin/antt" check --no-cache src/Base.antt >"$temp/fresh" 2>&1
for run in cold warm fresh; do
    grep -Fq '7 declaration(s) admitted, 0 rejected, 0 with holes' "$temp/$run" || fail "$run verdict"
done
if grep -Fq 'from the cache ON TRUST' "$temp/cold" "$temp/fresh"; then
    fail 'The cold and --no-cache runs must perform fresh checks'
fi
grep -Fq '7 of 7 declaration group(s) of this file' "$temp/warm" || fail 'Expected cache reuse'
uuid=$(dwarfdump --uuid "$bin/antt" | awk '/^UUID: / {print tolower($2)}' | tr -d '-')
[[ "$uuid" =~ ^[0-9a-f]{32}$ ]] || fail 'Could not read the binary UUID'
"$bin/antt" report src/Base.antt >"$temp/report"
grep -Fq ".bid-$uuid\"" "$temp/report" || fail 'Build ID disagrees with dwarfdump'
echo 'PASS Mach-O UUID, cold check, 7/7 warm cache hits and uncached check'

"$bin/antt" print --no-cache src/Base.antt >"$temp/Base.core.antt"
"$bin/antt-core" --kernel both "$temp/Base.core.antt" >"$temp/both" 2>&1 || { cat "$temp/both" >&2; exit 1; }
for line in 'kernel: new' 'kernel: proved' 'checked: 30 items' 'passed'; do
    grep -Fxq "$line" "$temp/both" || fail "Missing $line"
done
echo 'PASS both kernels rechecked all 30 freshly exported core items'
