#!/bin/bash
# ci-gate.sh — the whole local CI gate in one command (#270, #286).
#
# The gate used to be the root `swift test` alone. That run never reached:
#   - the tests that packages/* carry themselves (they are separate Swift
#     packages depended on by `path:`, so the root test plan does not include
#     them; #270), and
#   - the shell tests in scripts/tests/*.sh (#286).
# This script runs all three, keeps going after a failure so one run shows
# every red step, and exits non-zero if any step failed.
#
# Which packages: every packages/<pkg> that has tracked files under Tests/
# (`git ls-files 'packages/*/Tests/*'`), so a local-only package that happens
# to sit in packages/ is not picked up, and a tracked package that gains
# tests is picked up without editing this file.
#
# Usage:
#   scripts/ci-gate.sh                 # root + packages + shell tests
#   scripts/ci-gate.sh --shell-only    # scripts/tests/*.sh only (no Swift toolchain needed)
#   scripts/ci-gate.sh --skip-packages # root swift test + shell tests
#   scripts/ci-gate.sh --skip-root     # packages + shell tests
#   scripts/ci-gate.sh --resolver-fingerprint-checking warn   # see below
#
# Point the IDD gate at it: `ci.command` in .claude/.idd/local.json
# → "scripts/ci-gate.sh".
#
# SwiftPM's fingerprint check stays strict by default: a dependency whose tag
# no longer matches the recorded fingerprint fails the run. A machine that has
# to accept such a tag says so in its own gate command, with
# `--resolver-fingerprint-checking warn`; it is passed to every `swift test`.
#
# The shebang is /bin/bash, which is bash 3.2 on macOS: no mapfile, no
# associative arrays (#287). The shell tests run under /bin/bash too, not the
# bash found on PATH, so a bash 4 construct fails here and not later.

set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT" || exit 2

RUN_SWIFT=1
RUN_PACKAGES=1
SWIFT_TEST=(swift test)
while [ $# -gt 0 ]; do
    case "$1" in
        --shell-only) RUN_SWIFT=0; RUN_PACKAGES=0 ;;
        --skip-packages) RUN_PACKAGES=0 ;;
        --skip-root) RUN_SWIFT=0 ;;
        -h|--help) awk 'NR > 1 { if (!/^#/) exit; print }' "$ROOT/scripts/ci-gate.sh"; exit 0 ;;
        --resolver-fingerprint-checking)
            case "${2:-}" in
                strict|warn) SWIFT_TEST+=("$1" "$2"); shift ;;
                *) echo "ci-gate: $1 needs strict or warn" >&2; exit 64 ;;
            esac ;;
        *) echo "ci-gate: unknown option: $1" >&2; exit 64 ;;
    esac
    shift
done

FAILED=()

step() {
    local name="$1"; shift
    echo "==> $name"
    if "$@" </dev/null; then
        echo "    ok: $name"
    else
        echo "    FAIL: $name" >&2
        FAILED+=("$name")
    fi
}

if [ "$RUN_SWIFT" -eq 1 ]; then
    step "swift test (root)" "${SWIFT_TEST[@]}"
fi

if [ "$RUN_PACKAGES" -eq 1 ]; then
    # Exit status checked on its own, not lost inside a pipeline (#296).
    if ! PACKAGE_TEST_FILES=$(git ls-files 'packages/*/Tests/*'); then
        echo "ci-gate: git ls-files 'packages/*/Tests/*' failed" >&2
        FAILED+=("list packages with tests")
    else
        while IFS= read -r pkg; do
            if [ -n "$pkg" ]; then
                step "swift test (packages/$pkg)" "${SWIFT_TEST[@]}" --package-path "packages/$pkg"
            fi
        done < <(printf '%s\n' "$PACKAGE_TEST_FILES" | sed -E 's#^packages/([^/]+)/.*#\1#' | sort -u)
    fi
fi

for test_script in scripts/tests/*.sh; do
    step "$test_script" /bin/bash "$test_script"
done

echo
if [ "${#FAILED[@]}" -ne 0 ]; then
    echo "ci-gate: ${#FAILED[@]} step(s) failed:" >&2
    for name in "${FAILED[@]}"; do echo "  - $name" >&2; done
    exit 1
fi
echo "ci-gate: all steps passed"
