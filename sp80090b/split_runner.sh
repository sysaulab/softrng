#!/usr/bin/env bash
# Usage: collect.sh <program> [args...]
#
# Runs <program> 1000 times, captures up to 1000 bytes of stdout from
# each run, and appends those bytes to output.bin (override with $OUT).

set -u

if [ $# -lt 1 ]; then
    printf 'usage: %s <program> [args...]\n' "$0" >&2
    exit 1
fi

OUT="${OUT:-output.bin}"
: > "$OUT"     # truncate / create

for ((i = 0; i < 1000; i++)); do
    # 2>&1 before the pipe if you also want stderr captured.
    "$@" 2>/dev/null | head -c 1000 >> "$OUT"
    # A SIGPIPE on "$@" is expected when it writes more than 1000 bytes,
    # so we deliberately don't use `set -e` / `pipefail` here.
done

printf 'Wrote %s bytes to %s\n' "$(wc -c < "$OUT")" "$OUT"
