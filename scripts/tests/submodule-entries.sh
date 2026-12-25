#!/bin/bash
# Every submodule entry (gitlink) in the index must have a url in .gitmodules (#351).
#
# `git add -A` in a working tree that holds another clone records that clone as a
# submodule without a url. `git submodule update --init` then stops for everyone,
# and none of the real submodules are fetched.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

entries=$(git ls-files --stage | awk '$1 == "160000"' | cut -f2-)
if [ -z "$entries" ]; then
    echo "FAIL: no submodule entry found; mcp/ has three" >&2
    exit 1
fi

bad=0
while IFS= read -r path; do
    name=$(git config -f .gitmodules --get-regexp '^submodule\..*\.path$' |
        awk -v p="$path" 'substr($0, index($0, " ") + 1) == p { sub(/\.path$/, "", $1); print $1 }')
    if [ -z "$name" ] || ! git config -f .gitmodules --get "$name.url" >/dev/null; then
        echo "FAIL: $path is recorded as a submodule but has no url in .gitmodules" >&2
        bad=1
    fi
done <<<"$entries"

[ "$bad" -eq 0 ] || exit 1
echo "submodule-entries: $(printf '%s\n' "$entries" | wc -l | tr -d ' ') entries, all with a url"
