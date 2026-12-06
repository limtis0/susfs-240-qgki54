#!/usr/bin/env bash
set -euo pipefail

TREE="${1:?usage: apply.sh <kernel-tree>}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERIES="$HERE/patches/series"

[ -f "$SERIES" ] || {
    echo "missing $SERIES" >&2; exit 1
}

while IFS= read -r entry; do
    [ -n "$entry" ] || continue
    case "$entry" in \#*) continue ;; esac
    echo "applying $entry"
    patch -d "$TREE" -p1 --forward <"$HERE/patches/$entry"
done <"$SERIES"

cp -a "$HERE/vendor/fs/." "$TREE/fs/"
cp -a "$HERE/vendor/include/linux/." "$TREE/include/linux/"

echo "done"
