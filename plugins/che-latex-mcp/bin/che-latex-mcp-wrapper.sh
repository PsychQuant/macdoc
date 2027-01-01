#!/bin/bash
# Wrapper for che-latex-mcp
# Auto-download binary from GitHub Release if missing or stale.
# Source builds in $HOME/Developer/... are NEVER auto-replaced.
#
# A download is started only when its SHA-256 is the published one and it is signed with the Developer ID of team
# 6W377FS7BS; the installed copy is checked again before every start. Anything else is refused, as in the other MCP
# plugins of this marketplace. Tests: scripts/tests/che-latex-mcp-wrapper.sh
#
# Issue numbers below without a repository name are of PsychQuant/psychquant-claude-plugins, where this file came from.

BINARY_NAME="che-latex-mcp"
GITHUB_REPO="PsychQuant/che-latex-mcp"
INSTALL_DIR="$HOME/bin"
INSTALLED_BINARY="$INSTALL_DIR/$BINARY_NAME"
VERSION_FILE="$INSTALL_DIR/.${BINARY_NAME}.version"
DESIRED_VERSION="0.7.0"

# 0.7.0 and later need macOS 15; 0.6.0 is the last version for older systems.
OS_MAJOR=$(sw_vers -productVersion 2>/dev/null | cut -d. -f1)
if [[ "$OS_MAJOR" =~ ^[0-9]+$ ]] && (( OS_MAJOR < 15 )); then DESIRED_VERSION="0.6.0"; fi
PLUGIN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Find binary: the installed release, or else a source build. Copies elsewhere are not started: nothing checks them.
BINARY=""
for loc in \
    "$INSTALLED_BINARY" \
    "$HOME/Developer/che-mcps/che-latex-mcp/.build/release/$BINARY_NAME" \
    "$HOME/Developer/che-mcps/che-latex-mcp/.build/debug/$BINARY_NAME"
do
    [[ -x "$loc" ]] && BINARY="$loc" && break
done

# --- Install from a GitHub release ---
# These functions do not use api.github.com: its limit for callers without a login, 60 requests an hour, is shared by
# everyone behind one address (#170).

# Succeeds when file $1 is signed with a Developer ID Application certificate of team 6W377FS7BS. The requirement is
# what makes this sound: --verify alone accepts an ad-hoc signature, and the text of `codesign -dvv` can be forged
# (PsychQuant/macdoc#112).
is_ours() {
    codesign --verify --strict \
        -R '=anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = "6W377FS7BS"' \
        "$1" 2>/dev/null
}

# Prints the SHA-256 published for asset $2 of release v$3 of repository $1, or nothing.
published_sha256() {
    local base="https://github.com/$1/releases" sum
    sum=$(curl -sL --max-time 10 "$base/download/v$3/$2.sha256" 2>/dev/null | grep -oE '^[0-9a-f]{64}' | head -1)
    [[ -n "$sum" ]] || sum=$(curl -sL --max-time 10 "$base/expanded_assets/v$3" 2>/dev/null |
        awk -v asset="/releases/download/v$3/$2\"" '
            index($0, "/releases/download/") { found = index($0, asset) }
            found && match($0, /sha256:[0-9a-f]+/) { print substr($0, RSTART + 7, RLENGTH - 7); exit }' |
        grep -xE '[0-9a-f]{64}')
    echo "$sum"
}

# Downloads $1 to $2. Otherwise it sets INSTALL_ERROR and returns 2 when the server has no such file, else 1.
download() {
    local out status
    # ~/.curlrc stays in use, because it can hold a proxy. Its "no-clobber" would write beside an existing file, its
    # "remote-time" would make the file look old, and with its "fail" or "fail-with-body" curl ends with 22 after a 404,
    # but prints the status all the same.
    rm -f "$2"
    out=$(curl -sSL --no-remote-time --connect-timeout 10 --max-time 300 -w '\n%{http_code}' -o "$2" "$1" 2>&1)
    status=$?
    if [[ $status -ne 0 && $status -ne 22 ]]; then
        status=$(sed -n '/^curl: (/{p;q;}' <<< "$out")      # "verbose" prints other lines before the error
        INSTALL_ERROR="the download failed: ${status:-${out%%$'\n'*}}"
        return 1
    fi
    status="${out##*$'\n'}"
    case "$status" in
        200) return 0 ;;
        404) INSTALL_ERROR="the release has no such file (HTTP 404): $1"; return 2 ;;
        403|429) INSTALL_ERROR="GitHub refused the request (HTTP $status), as it does after too many requests from one network; try again later" ;;
        *) INSTALL_ERROR="GitHub answered HTTP $status for $1" ;;
    esac
    return 1
}

# Succeeds when file $1 begins like a program: a Mach-O file, for several processors or for one, or a script.
is_program() {
    case "$(od -An -tx1 -N4 "$1" 2>/dev/null | tr -d '[:space:]')" in
        cafebabe|cffaedfe|2321*) return 0 ;;
    esac
    return 1
}

# Installs asset $2 of repository $1 at $3, from release v$4. A release without the file is an error: the latest one is
# not what this plugin was released with.
# $3 is replaced by a rename, only once the new file is complete and checked: writing into it would make macOS kill
# every server started from it while an older one runs (#171).
# On failure it returns 1, INSTALL_ERROR says why, and $3 is as it was.
install_release() {
    local base="https://github.com/$1/releases" version="$4" tmp result sum got
    INSTALL_ERROR=""
    # left behind by a wrapper that was killed during a download; the slash makes find enter a symbolic link
    find "$(dirname "$3")/" -maxdepth 1 -name "$2.download.*" -mmin +60 -delete 2>/dev/null
    if ! tmp=$(mktemp "$3.download.XXXXXX" 2>&1); then
        INSTALL_ERROR="$tmp"
        return 1
    fi
    download "$base/download/v$version/$2" "$tmp"; result=$?
    # A network that answers every request with a page of its own hides the checksum as well (#179)
    if [[ $result -eq 0 ]] && ! is_program "$tmp"; then
        INSTALL_ERROR="the download is not a program: the login or filter page of a network can come in its place"
        result=1
    fi
    if [[ $result -eq 0 ]]; then
        sum=$(published_sha256 "$1" "$2" "$version")
        if [[ -z "$sum" ]]; then
            INSTALL_ERROR="its published SHA-256 could not be read, so the download cannot be checked"
            result=1
        elif ! got=$(shasum -a 256 2>/dev/null < "$tmp"); then
            INSTALL_ERROR="the SHA-256 of the download could not be computed with shasum"
            result=1
        elif [[ "${got%% *}" != "$sum" ]]; then
            INSTALL_ERROR="the download does not match its published SHA-256 (expected $sum, got ${got%% *})"
            result=1
        elif ! is_ours "$tmp"; then
            INSTALL_ERROR="the download is not signed with the Developer ID of team 6W377FS7BS"
            result=1
        fi
    fi
    if [[ $result -eq 0 ]] && ! got=$( { chmod 755 "$tmp" && mv -f "$tmp" "$3"; } 2>&1 ); then
        INSTALL_ERROR="$got"
        result=1
    fi
    [[ $result -eq 0 ]] || { rm -f "$tmp"; return 1; }
}
# --- End of: install from a GitHub release ---

# Decide whether to download.
NEED_DOWNLOAD=false
REASON=""
INSTALLED_VERSION=""
[[ -f "$VERSION_FILE" ]] && INSTALLED_VERSION=$(tr -d '[:space:]' < "$VERSION_FILE" 2>/dev/null || true)

if [[ -z "$BINARY" ]]; then
    NEED_DOWNLOAD=true
    REASON="binary not installed"
elif [[ "$BINARY" == "$INSTALLED_BINARY" ]] && [[ "$INSTALLED_VERSION" != "$DESIRED_VERSION" ]]; then
    # Only auto-upgrade installed binaries; never touch source builds.
    # Claude Code marks the directory of a plugin version that an update or a rollback has replaced. A session from
    # before keeps running this wrapper from there: the binary belongs to the version that is installed now (#181).
    if [[ -e "$PLUGIN_ROOT/.orphaned_at" ]]; then
        echo "$BINARY_NAME: this session runs a copy of the plugin that is no longer the installed one — starting the binary as it is (v${INSTALLED_VERSION:-unknown}, this session's plugin wants v$DESIRED_VERSION)" >&2
    else
        NEED_DOWNLOAD=true
        REASON="plugin wants v${DESIRED_VERSION}, installed is v${INSTALLED_VERSION:-unknown}"
    fi
elif [[ "$BINARY" == "$INSTALLED_BINARY" ]] && ! is_ours "$INSTALLED_BINARY"; then
    # Installed by a wrapper that did not check signatures, or changed since.
    NEED_DOWNLOAD=true
    REASON="the installed copy is not signed with the Developer ID of team 6W377FS7BS"
fi

if $NEED_DOWNLOAD; then
    echo "$BINARY_NAME: $REASON — downloading from $GITHUB_REPO..." >&2
    mkdir -p "$INSTALL_DIR"
    if install_release "$GITHUB_REPO" "$BINARY_NAME" "$INSTALLED_BINARY" "$DESIRED_VERSION"; then
        echo "$DESIRED_VERSION" > "$VERSION_FILE"
        xattr -d com.apple.quarantine "$INSTALLED_BINARY" 2>/dev/null || true
        echo "$BINARY_NAME: installed v$DESIRED_VERSION (SHA-256 and Developer ID checked)" >&2
        BINARY="$INSTALLED_BINARY"
    elif [[ -x "$INSTALLED_BINARY" ]] && is_ours "$INSTALLED_BINARY"; then
        echo "$BINARY_NAME: WARNING — $INSTALL_ERROR. Keeping the existing binary" >&2
        BINARY="$INSTALLED_BINARY"      # another session can have installed it during the download
    else
        echo "$BINARY_NAME: ERROR — $INSTALL_ERROR" >&2
        echo "  Install manually: https://github.com/$GITHUB_REPO/releases" >&2
        echo "  Or build from source:" >&2
        echo "    git clone https://github.com/$GITHUB_REPO.git ~/Developer/che-mcps/che-latex-mcp" >&2
        echo "    cd ~/Developer/che-mcps/che-latex-mcp && swift build -c release" >&2
        exit 1
    fi
fi

# Also reached without a download, by a session that runs a replaced copy of the plugin.
if [[ "$BINARY" == "$INSTALLED_BINARY" ]] && ! is_ours "$BINARY"; then
    echo "$BINARY_NAME: ERROR — $BINARY is not signed with the Developer ID of team 6W377FS7BS; not starting it" >&2
    exit 1
fi

exec "$BINARY" "$@"
