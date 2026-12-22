#!/usr/bin/env bash
# Runs the runes-crush checks: capability audit, crush-test suite,
# fixture diffs against the reference code-runes binary, crush-pkg
# check. Exits 0 only when all pass.
#
# Toolchain: prebuilt Crush 0.13.0. Defaults look for sibling checkouts
# next to this repo (../crush-bin, ../text-crush, ../crush-test,
# ../bin/code-runes); override with CRUSH_RUN / CRUSH_PKG / TEXT_SRC /
# CRUSH_TEST_SRC / CODE_RUNES.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
PREBUILT="$ROOT/../crush-bin/crush-0.13.0-x86_64-unknown-linux-gnu"
CRUSH_RUN="${CRUSH_RUN:-$PREBUILT/crush-run}"
CRUSH_PKG="${CRUSH_PKG:-$PREBUILT/crush-pkg}"
TEXT_SRC="${TEXT_SRC:-$ROOT/../text-crush/src}"
CRUSH_TEST_SRC="${CRUSH_TEST_SRC:-$ROOT/../crush-test/src}"
CODE_RUNES="${CODE_RUNES:-$ROOT/../bin/code-runes}"
TREE="$ROOT/tests/fixtures/tree"
STREAMS="$ROOT/tests/fixtures/streams"

echo "=== 1. Capability audit on src/cli.crush ==="
CAPS_OUT="$("$CRUSH_RUN" caps -L "$ROOT/src" -L "$TEXT_SRC" "$ROOT/src/cli.crush")"
echo "$CAPS_OUT"
# 0.13.0 audit prints "--fs:", 0.15.x prints "--fs-read-only:"; caps identical.
if ! echo "$CAPS_OUT" | grep -qE "^    --fs(-read-only)?: fs\.exists, fs\.is_file, fs\.list, fs\.read$"; then
    echo "FAIL: cli.crush must need exactly fs.exists, fs.is_file, fs.list, fs.read"
    exit 1
fi
echo "OK: needs exactly fs.exists, fs.is_file, fs.list, fs.read"

echo ""
echo "=== 2. crush-test suite ==="
"$CRUSH_RUN" run -L "$ROOT/src" -L "$TEXT_SRC" -L "$CRUSH_TEST_SRC" \
    --fs --fs-root "$TREE" --max-steps 50000000 \
    "$ROOT/tests/test_runes.crush" < /dev/null

echo ""
echo "=== 3. Fixture diffs vs reference code-runes ==="
# Every stream in tests/fixtures/streams must produce byte-identical
# output and the same exit code as upstream `code-runes run`
# (unicode.runes covers non-ASCII content, names, values and the
# 200-byte clip boundary; no allowlisted divergences in these
# streams). Known divergences (bad-pattern wording,
# binary-extension refusal, regex subset) are documented in
# README.md and deliberately kept out of the fixtures.
for stream in "$STREAMS"/*.runes; do
    name="$(basename "$stream")"
    set +e
    "$CODE_RUNES" run --root "$TREE" < "$stream" > "/tmp/runes-upstream-$name.out"
    up_rc=$?
    "$CRUSH_RUN" run -L "$ROOT/src" -L "$TEXT_SRC" \
        --fs --fs-root "$TREE" --max-steps 50000000 \
        "$ROOT/src/cli.crush" -- --root . < "$stream" > "/tmp/runes-ours-$name.out"
    our_rc=$?
    set -e
    if [ "$up_rc" -ne "$our_rc" ]; then
        echo "FAIL: $name exit codes differ (upstream $up_rc, ours $our_rc)"
        exit 1
    fi
    if ! diff -u "/tmp/runes-upstream-$name.out" "/tmp/runes-ours-$name.out"; then
        echo "FAIL: $name output differs from upstream"
        exit 1
    fi
    echo "OK: $name byte-identical (exit $our_rc)"
done

echo ""
echo "=== 4. crush-pkg check ==="
(cd "$ROOT" && "$CRUSH_PKG" check)

echo ""
echo "ALL RUNES-CRUSH CHECKS PASSED."
