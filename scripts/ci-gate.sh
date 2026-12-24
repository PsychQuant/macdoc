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
#
# Point the IDD gate at it: `ci.command` in .claude/.idd/local.json
# → "scripts/ci-gate.sh".
#
# Every `swift test` runs with --resolver-fingerprint-checking warn, as the
# gate command did before this script: a recorded fingerprint that differs
# from the remote tag is reported, not fatal.
#
# The shebang is /bin/bash, which is bash 3.2 on macOS: no mapfile, no
# associative arrays (#287). The shell tests run under /bin/bash too, not the
# bash found on PATH, so a bash 4 construct fails here and not later.

set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT" || exit 2

RUN_SWIFT=1
RUN_PACKAGES=1
for arg in "$@"; do
    case "$arg" in
        --shell-only) RUN_SWIFT=0; RUN_PACKAGES=0 ;;
        --skip-packages) RUN_PACKAGES=0 ;;
        -h|--help) awk 'NR > 1 { if (!/^#/) exit; print }' "$ROOT/scripts/ci-gate.sh"; exit 0 ;;
        *) echo "ci-gate: unknown option: $arg" >&2; exit 64 ;;
    esac
done

SWIFT_TEST=(swift test --resolver-fingerprint-checking warn)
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
