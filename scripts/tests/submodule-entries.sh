#!/bin/bash
# Every submodule entry (gitlink) in the index must have a url in .gitmodules (#351).
#
# `git add -A` in a working tree that holds another clone records that clone as a
# submodule without a url. `git submodule update --init` then stops for everyone,
# and none of the real submodules are fetched.
#
# Both sides are read from the index, NUL-separated: that is what a commit would
# hold, and a path may contain spaces or characters git would quote.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../.."

if ! git cat-file -e :.gitmodules 2>/dev/null; then
    echo "FAIL: .gitmodules is not in the index" >&2
    exit 1
fi

# Prints the url of the section whose path is $1; nothing when there is none.
url_of() {
    local record key
    while IFS= read -r -d '' record; do
        key=${record%%$'\n'*}
        if [ "${record#*$'\n'}" = "$1" ]; then
            git config --blob :.gitmodules --get "${key%.path}.url" || true
            return 0
        fi
    done < <(git config --blob :.gitmodules -z --get-regexp '^submodule\..*\.path$' || true)
}

count=0
bad=0
while IFS= read -r -d '' entry; do
    case "$entry" in
        "160000 "*) ;;
        *) continue ;;
    esac
    count=$((count + 1))
    path=${entry#*$'\t'}
    if [ -z "$(url_of "$path")" ]; then
        echo "FAIL: $path is recorded as a submodule but has no url in .gitmodules" >&2
        bad=1
    fi
done < <(git ls-files --stage -z)

if [ "$count" -eq 0 ]; then
    echo "FAIL: no submodule entry found; mcp/ has three" >&2
    exit 1
fi
[ "$bad" -eq 0 ] || exit 1
echo "submodule-entries: $count entries, all with a url"
