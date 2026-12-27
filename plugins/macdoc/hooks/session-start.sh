#!/bin/bash
# macdoc plugin SessionStart hook — ensure ~/bin/macdoc matches the plugin's
# pinned binary_version (PsychQuant/macdoc#114).
#
# Contract: FAIL-SOFT for the session (any problem → one stderr line, exit 0 —
# never break session start), FAIL-CLOSED for the artifact (mandatory sha256 +
# Developer ID requirement — the same ruler as the MCP wrappers and the
# release gate — before anything is installed to ~/bin).
#
# Install target is the shared ~/bin ON PURPOSE (unlike the MCP wrappers'
# plugin-scoped .bin-cache, #117): the CLI is a user-facing PATH tool and
# ~/bin IS its destination; the cross-marketplace binary collision problem
# does not apply to a CLI the user invokes by name.

set -u

# The install target commonly lives in ~/bin, which may also lead PATH. Never
# resolve trust-chain utilities through a user-writable directory (#161).
PATH="/usr/bin:/bin:/usr/sbin:/sbin"
export PATH

REPO="PsychQuant/macdoc"
BINARY_NAME="macdoc"
[ -n "${HOME:-}" ] || exit 0   # no HOME (exotic env) — nothing sane to do, never break session
INSTALL_DIR="${MACDOC_INSTALL_DIR:-$HOME/bin}"   # override for tests
BINARY="$INSTALL_DIR/$BINARY_NAME"
REQUIREMENT='=anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = "6W377FS7BS"'

note() { echo "macdoc plugin: $1" >&2; }
soft_exit() { note "$1"; exit 0; }   # fail-soft: never break session start

[ "$(/usr/bin/uname -m)" = "arm64" ] || exit 0   # arm64-only release; Intel builds from source (silent — not an error)

PLUGIN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN_JSON="$PLUGIN_ROOT/.claude-plugin/plugin.json"
[ -f "$PLUGIN_JSON" ] || exit 0
VERIFY_LIB="$PLUGIN_ROOT/hooks/session-start-verify.sh"
[ -f "$VERIFY_LIB" ] || soft_exit "verification library missing — refusing to trust or install a resident binary"
# Runtime path is derived from this plugin root.
# shellcheck disable=SC1090,SC1091
. "$VERIFY_LIB"

WANT=$(grep -oE '"binary_version"[[:space:]]*:[[:space:]]*"[^"]+"' "$PLUGIN_JSON" 2>/dev/null \
    | head -1 | sed -E 's/.*"([^"]+)"$/\1/' || true)
[ -n "$WANT" ] || exit 0   # no pinned CLI version — nothing to manage
WANT_SHA=$(grep -oE '"binary_sha256"[[:space:]]*:[[:space:]]*"[^"]+"' "$PLUGIN_JSON" 2>/dev/null \
    | head -1 | sed -E 's/.*"([^"]+)"$/\1/' || true)
[[ "$WANT_SHA" =~ ^[0-9a-fA-F]{64}$ ]] \
    || soft_exit "missing/malformed binary_sha256 in plugin.json — refusing to trust or install a resident binary"

# Exec-time re-verification happens before even asking the resident binary for
# its version. A binary that merely prints WANT must never reach a fast path
# unless its Developer ID chain + Team requirement is valid (#161).
RESIDENT_VERIFIED=false
if [ -x "$BINARY" ]; then
    if macdoc_verify_binary "$BINARY" "$REQUIREMENT"; then
        RESIDENT_SHA=$(macdoc_sha256_file "$BINARY")
        [ "$RESIDENT_SHA" = "$WANT_SHA" ] && RESIDENT_VERIFIED=true
    fi
fi

# SessionStart never executes the resident binary. Its version comes only from
# the installer-written sidecar, after the resident bytes pass codesign. This
# removes the verify-then-exec path-swap window; missing/stale sidecars cause a
# verified replacement download rather than probing untrusted executable code.
GUARD="$INSTALL_DIR/.${BINARY_NAME}.installed_version"
# 2>/dev/null must precede the < redirection: redirections apply left to
# right, so a missing sidecar (first install) otherwise prints an error.
HAVE=$(tr -d '[:space:]' 2>/dev/null < "$GUARD" || true)
$RESIDENT_VERIFIED && [ "$HAVE" = "$WANT" ] && exit 0

# ~/bin is shared by every open session, and a session that was open before a
# plugin update still runs the older hook on resume and compact. Keep a newer
# release instead of putting this plugin's older one over it (#385). Only the
# signature and the sidecar vouch for it here. If the sidecar is wrong, a
# session with the newer plugin sees that the bytes differ and reinstalls.
# To go back on purpose: remove the sidecar, then start a session.
keep_newer_resident() {
    local newer
    newer=$(macdoc_newer_resident "$BINARY" "$GUARD" "$WANT" "$REQUIREMENT") || return 0
    soft_exit "keeping macdoc v$newer, which is newer than this plugin's v$WANT"
}
keep_newer_resident

mkdir -p "$INSTALL_DIR" 2>/dev/null || soft_exit "cannot create $INSTALL_DIR — skipping auto-install"
TMP=$(mktemp "$INSTALL_DIR/.${BINARY_NAME}.download.XXXXXX" 2>/dev/null) || soft_exit "mktemp failed — skipping auto-install"
trap 'rm -f "$TMP"' EXIT

URL="https://github.com/$REPO/releases/download/v$WANT/$BINARY_NAME"
/usr/bin/curl -fsSL --proto '=https' --tlsv1.2 --max-time 300 "$URL" -o "$TMP" 2>/dev/null \
    || soft_exit "download failed for v$WANT; resident binary was not executed. Manual: https://github.com/$REPO/releases"

EXPECTED=$(/usr/bin/curl -fsSL --proto '=https' --tlsv1.2 --max-time 30 "$URL.sha256" 2>/dev/null | /usr/bin/head -1 | /usr/bin/awk '{print $1}')
[[ "$EXPECTED" =~ ^[0-9a-fA-F]{64}$ ]] \
    || soft_exit "missing/malformed .sha256 asset — refusing to install unverified binary"
macdoc_verify_candidate "$TMP" "$EXPECTED" "$WANT_SHA" "$REQUIREMENT"
CANDIDATE_RC=$?
case "$CANDIDATE_RC" in
    0) ;;
    10) soft_exit "release sha256 asset does not match pinned binary_sha256 — refusing to install" ;;
    11) soft_exit "sha256 mismatch — refusing to install" ;;
    12) soft_exit "code-signature verification failed (not Developer ID Team 6W377FS7BS) — refusing to install" ;;
    *) soft_exit "candidate verification failed unexpectedly — refusing to install" ;;
esac

chmod +x "$TMP" || soft_exit "chmod failed"
# Another session may have installed a newer release during the download.
keep_newer_resident
mv "$TMP" "$BINARY" || soft_exit "install mv failed"
trap - EXIT
echo "$WANT" > "$GUARD" 2>/dev/null || true
note "installed macdoc v$WANT to $INSTALL_DIR (sha256 + Developer ID verified)"
exit 0
