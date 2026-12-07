#!/usr/bin/env bash
set -euo pipefail

TREE="${1:?usage: apply.sh <kernel-tree>}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERIES="$HERE/patches/series"

[ -f "$SERIES" ] || {
    echo "missing $SERIES" >&2
    exit 1
}

if [ ! -f "$TREE/Makefile" ] || [ ! -d "$TREE/fs" ] || [ ! -d "$TREE/include/linux" ]; then
    echo "error: $TREE is not a kernel tree (expected Makefile, fs/ and include/linux/)" >&2
    exit 1
fi

while IFS= read -r entry; do
    [ -n "$entry" ] || continue
    case "$entry" in \#*) continue ;; esac
    echo "applying $entry"
    if ! patch -d "$TREE" -p1 --batch --forward <"$HERE/patches/$entry"; then
        echo "error: failed to apply $entry to $TREE" >&2
        exit 1
    fi
done <"$SERIES"

cp -a "$HERE/vendor/fs/." "$TREE/fs/"
cp -a "$HERE/vendor/include/linux/." "$TREE/include/linux/"

echo "done"
