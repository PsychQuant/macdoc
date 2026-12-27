#!/bin/bash

# Shared verification primitives for the macdoc SessionStart hook. Production
# and tests call these exact functions; trust-chain executables are fixed.

macdoc_verify_binary() {
    /usr/bin/codesign --verify --strict -R "$2" "$1" 2>/dev/null
}

macdoc_sha256_file() {
    /usr/bin/shasum -a 256 "$1" 2>/dev/null | /usr/bin/awk '{print $1}'
}

# macdoc_version_newer <recorded> <pinned>: true when both are plain X.Y.Z and
# <recorded> is the higher one. Anything else is "not newer": a sidecar that
# cannot be read never keeps a binary in place (#385).
macdoc_version_newer() {
    local re='^(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})$'
    local a1 a2 a3
    [[ "$1" =~ $re ]] || return 1
    a1=${BASH_REMATCH[1]}; a2=${BASH_REMATCH[2]}; a3=${BASH_REMATCH[3]}
    [[ "$2" =~ $re ]] || return 1
    [ "$a1" -eq "${BASH_REMATCH[1]}" ] || { [ "$a1" -gt "${BASH_REMATCH[1]}" ]; return; }
    [ "$a2" -eq "${BASH_REMATCH[2]}" ] || { [ "$a2" -gt "${BASH_REMATCH[2]}" ]; return; }
    [ "$a3" -gt "${BASH_REMATCH[3]}" ]
}

# macdoc_newer_resident <binary> <sidecar> <pinned> <requirement>: prints the
# recorded version when <binary> is validly signed and recorded as newer.
macdoc_newer_resident() {
    local have
    have=$(/usr/bin/tr -d '[:space:]' 2>/dev/null < "$2") || return 1
    macdoc_version_newer "$have" "$3" || return 1
    [ -x "$1" ] && macdoc_verify_binary "$1" "$4" || return 1
    echo "$have"
}

# macdoc_wait_for_lock <fd>: waits until this process holds the lock on the open
# file <fd>. The kernel drops the lock when the holders are gone, however they
# end. perl, because lockf(1) cannot be counted on in every supported macOS.
macdoc_wait_for_lock() {
    /usr/bin/env -i /usr/bin/perl -e \
        'use Fcntl ":flock"; open(my $f, ">>&=", $ARGV[0]) or exit 1; exit(flock($f, LOCK_EX) ? 0 : 1)' "$1" 2>/dev/null
}

# Return codes identify the failed gate without parsing prose:
# 10 = release asset digest differs from plugin pin
# 11 = downloaded bytes differ from plugin pin
# 12 = candidate does not satisfy the Developer ID requirement
macdoc_verify_candidate() {
    local candidate=$1
    local release_sha=$2
    local pinned_sha=$3
    local requirement=$4

    [ "$release_sha" = "$pinned_sha" ] || return 10
    [ "$(macdoc_sha256_file "$candidate")" = "$pinned_sha" ] || return 11
    macdoc_verify_binary "$candidate" "$requirement" || return 12
}
