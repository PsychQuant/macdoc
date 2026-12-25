#!/bin/bash
# Tests for plugins/che-latex-mcp/bin/che-latex-mcp-wrapper.sh (#258).
#
# The wrapper must never start a downloaded program it could not check: no
# published SHA-256, a different SHA-256, a signature that is not ours, or a
# pinned release without the file all refuse. curl and codesign are stubs, and
# HOME is a temporary directory: nothing is downloaded or installed for real.

set -u
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
WRAPPER="$ROOT/plugins/che-latex-mcp/bin/che-latex-mcp-wrapper.sh"
PINNED=$(sed -nE 's/^DESIRED_VERSION="([^"]+)"$/\1/p' "$WRAPPER")
WORK=$(mktemp -d) || exit 1
trap 'rm -rf "$WORK"' EXIT
FAILS=0

check() {   # name, result of the condition
    if [ "$2" -eq 0 ]; then
        echo "  ok   $1"
    else
        echo "  FAIL $1" >&2
        sed 's/^/       /' "$WORK/err" >&2
        FAILS=$((FAILS + 1))
    fi
}

# A program that says it ran, so the test can tell one from another.
program() { printf '#!/bin/bash\necho "RAN %s"\n' "$1"; }

setup() {
    rm -rf "$WORK/home" "$WORK/bin" "$WORK/urls"
    mkdir -p "$WORK/home/bin" "$WORK/bin"
    program new > "$WORK/asset"
    shasum -a 256 "$WORK/asset" | awk '{print $1}' > "$WORK/sha"
    ASSET_STATUS=200
    SIGNED="new"
    cat > "$WORK/bin/curl" <<'STUB'
#!/bin/bash
out="" url=""
while [ $# -gt 0 ]; do
    case "$1" in
        -o) out="$2"; shift ;;
        https://*) url="$1" ;;
    esac
    shift
done
echo "$url" >> "$WORK/urls"
case "$url" in
    *.sha256) cat "$WORK/sha" ;;
    */expanded_assets/*) : ;;
    */releases/latest) printf 'location: https://github.com/o/r/releases/tag/v9.9.9\r\n' ;;
    */download/v9.9.9/*|*/latest/download/*) cp "$WORK/asset" "$out"; printf '\n200' ;;
    *) [ "$ASSET_STATUS" = 200 ] && cp "$WORK/asset" "$out"; printf '\n%s' "$ASSET_STATUS" ;;
esac
STUB
    # Accepts a file only when it holds one of the programs named in SIGNED.
    cat > "$WORK/bin/codesign" <<'STUB'
#!/bin/bash
for file in "$@"; do :; done
for name in $SIGNED; do grep -q "RAN $name\"" "$file" && exit 0; done
exit 1
STUB
    chmod 755 "$WORK/bin/curl" "$WORK/bin/codesign"
}

run() {
    env HOME="$WORK/home" PATH="$WORK/bin:/usr/bin:/bin" WORK="$WORK" ASSET_STATUS="$ASSET_STATUS" SIGNED="$SIGNED" \
        /bin/bash "$WRAPPER" > "$WORK/out" 2> "$WORK/err"
    STATUS=$?
}

installed() { [ -e "$WORK/home/bin/che-latex-mcp" ]; }

install_old() {   # the version recorded for it
    program old > "$WORK/home/bin/che-latex-mcp"
    chmod 755 "$WORK/home/bin/che-latex-mcp"
    echo "$1" > "$WORK/home/bin/.che-latex-mcp.version"
}

refused() { [ "$STATUS" -ne 0 ] && [ ! -s "$WORK/out" ]; }

setup; run
[ "$STATUS" -eq 0 ] && grep -qx "RAN new" "$WORK/out"
check "a checked and signed release is installed and started" $?
[ "$(cat "$WORK/home/bin/.che-latex-mcp.version")" = "$PINNED" ]
check "its version is recorded" $?

setup; : > "$WORK/sha"; run
refused && ! installed
check "no published SHA-256: refused, nothing installed" $?

setup; printf '%064d\n' 0 > "$WORK/sha"; run
refused && ! installed
check "another SHA-256: refused, nothing installed" $?

setup; SIGNED="other"; run
refused && ! installed
check "a signature that is not ours: refused, nothing installed" $?

setup; ASSET_STATUS=404; run
refused && ! installed && ! grep -q "latest" "$WORK/urls"
check "a pinned release without the file does not become the latest one" $?

setup; install_old "$PINNED"; run
grep -qx "RAN new" "$WORK/out"
check "an installed copy with the right version but no valid signature is replaced" $?

setup; install_old "$PINNED"; ASSET_STATUS=404; run
refused
check "and is not started when the replacement fails" $?

setup; install_old "0.0.1"; SIGNED="new old"; ASSET_STATUS=404; run
[ "$STATUS" -eq 0 ] && grep -qx "RAN old" "$WORK/out"
check "a signed older copy is kept when the download fails" $?

setup; install_old "$PINNED"; SIGNED="old"; run
[ "$STATUS" -eq 0 ] && grep -qx "RAN old" "$WORK/out" && [ ! -e "$WORK/urls" ]
check "a signed copy of the right version starts without the network" $?

setup; mkdir -p "$WORK/home/.local/bin"
program stray > "$WORK/home/.local/bin/che-latex-mcp"
chmod 755 "$WORK/home/.local/bin/che-latex-mcp"; run
[ "$STATUS" -eq 0 ] && grep -qx "RAN new" "$WORK/out"
check "an unchecked copy in another place is not started" $?

BUILD="$WORK/home/Developer/che-mcps/che-latex-mcp/.build/release"
setup; mkdir -p "$BUILD"
program build > "$BUILD/che-latex-mcp"
chmod 755 "$BUILD/che-latex-mcp"; run
[ "$STATUS" -eq 0 ] && grep -qx "RAN build" "$WORK/out" && [ ! -e "$WORK/urls" ]
check "a source build is started when no release is installed" $?

echo
if [ "$FAILS" -ne 0 ]; then
    echo "che-latex-mcp-wrapper: $FAILS failed" >&2
    exit 1
fi
echo "che-latex-mcp-wrapper: all tests passed"
