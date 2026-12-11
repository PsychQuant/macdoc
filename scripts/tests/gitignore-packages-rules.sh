#!/bin/bash
# Regression test for #191: root .gitignore's packages/* un-ignore rules.
#
# packages/* (root .gitignore) is a single-level glob — it only matches
# packages/<pkg> itself, never anything below it. Once a package directory
# is re-included with `!packages/<pkg>/`, git recurses into it and every
# file below is tracked by default (no per-file `!` exceptions needed or
# effective) EXCEPT where a separate, still-applicable rule matches (the
# generic .build/, .swiftpm/, DerivedData/, .DS_Store rules, or that
# package's own nested .gitignore). This script pins that behaviour down so
# it can't silently regress, and pins the exact set of packages intended to
# be tracked so a future package can't be silently un-tracked or a stray
# local-only package silently swept in.
#
# All four checks from the #191 diagnosis / orchestrator decision:
#   (a) a NEW source file in every intended package must NOT be ignored
#   (b) .build/, .swiftpm/, DerivedData/, .DS_Store under a package MUST
#       stay ignored
#   (c) a new file in a non-intended package (and a brand-new package dir)
#       MUST stay ignored
#   (d) no tracked file under packages/ is matched by the ignore rules, and
#       the packages with tracked files are exactly the packages that
#       .gitignore opens with `!packages/<pkg>/` (#286: this replaced a frozen
#       snapshot of `git ls-files packages/`, which fell behind every time a
#       legitimate file was added to a tracked package)
#
# Run against the *old* .gitignore (pre-#191 rewrite): (a) fails RED for the
# 6 packages that had tracked files but no `!packages/<pkg>/` line yet
# (html-to-word-swift, md-to-word-swift, pdf-to-docx-swift, pdf-to-md-swift,
# word-to-html-swift, biblatex-apa-swift); (b), (c), (d) already pass.
# After the rewrite, all four pass — GREEN.

set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$ROOT"

FAIL=0

fail() {
    echo "FAIL: $1" >&2
    FAIL=1
}

# --no-index: probe paths never touch the working tree or the git index, so
# there is no risk of git check-ignore silently short-circuiting on "this
# path is already tracked" (see #191 verdict: that confusion invalidated one
# of the diagnosis's own example checks).
is_ignored() {
    git check-ignore -q --no-index "$1"
}

# Every package under packages/ that currently has tracked content is
# intended to be trackable. Derived from git ls-files, not hardcoded, so
# adding a package's files to git without also opening it in .gitignore is
# exactly the failure this test exists to catch.
#
# A while-read loop, not `mapfile`: the shebang is /bin/bash, which on macOS is
# bash 3.2, and `mapfile` only exists from bash 4.0 (#287).
#
# `git ls-files` runs on its own and its exit status is checked before the
# list is read: inside a process substitution a failure would be lost, and a
# partial list would be tested and reported as PASS (#296).
if ! TRACKED_PACKAGE_FILES=$(git ls-files packages/); then
    fail "git ls-files packages/ failed; refusing to test a partial package list"
    exit 1
fi
INTENDED_PACKAGES=()
while IFS= read -r pkg; do
    if [ -n "$pkg" ]; then INTENDED_PACKAGES+=("$pkg"); fi
done < <(
    printf '%s\n' "$TRACKED_PACKAGE_FILES" | sed -E 's#^packages/([^/]+)/.*#\1#' | sort -u
)

# Stop here when the list is empty. Before bash 4.4, expanding an empty array
# under `set -u` aborts with "unbound variable", so the loops below would
# replace this message with a misleading one (#287).
if [ "${#INTENDED_PACKAGES[@]}" -eq 0 ]; then
    fail "no tracked packages found under packages/ — git ls-files packages/ came back empty; refusing to run a vacuous test"
    exit 1
fi

# Known local-only packages (separate git repos, cloned on demand per
# reference/README.md-style docs) that must NEVER appear in the intended
# list. If either ever does, the "non-intended package" control in check (c)
# below would silently stop testing anything — so guard it explicitly,
# rather than repeating the #191 diagnosis's own mistake of picking a
# control package that had quietly become intended.
NON_INTENDED_CONTROL="ooxml-swift"
for pkg in "${INTENDED_PACKAGES[@]}"; do
    if [ "$pkg" = "$NON_INTENDED_CONTROL" ]; then
        fail "control package '$NON_INTENDED_CONTROL' has tracked files — pick a different NON_INTENDED_CONTROL, this one is no longer a valid negative control"
    fi
done

echo "Intended packages (${#INTENDED_PACKAGES[@]}): ${INTENDED_PACKAGES[*]}"

# --- (a) new source file in every intended package must NOT be ignored ---
for pkg in "${INTENDED_PACKAGES[@]}"; do
    probe="packages/$pkg/Sources/__gitignore_probe__.swift"
    if is_ignored "$probe"; then
        fail "(a) new file in intended package '$pkg' is still ignored: $probe"
    fi
done

# --- (b) build-artifact directories under a package MUST stay ignored ---
for pkg in "${INTENDED_PACKAGES[@]}"; do
    for artifact in ".build/artifact.o" ".swiftpm/xcode/probe" "DerivedData/probe" ".DS_Store"; do
        probe="packages/$pkg/$artifact"
        if ! is_ignored "$probe"; then
            fail "(b) build artifact under intended package '$pkg' is NOT ignored: $probe"
        fi
    done
done

# --- (c) non-intended packages MUST stay fully ignored ---
# (b2) A library package's Package.resolved is written by every local
# `swift test` inside the package. Un-ignoring the package directory must not
# turn it into an untracked file. A package that deliberately tracks one
# (token-counter-swift pins a third-party fork) is skipped: git ignores
# tracked files' ignore status anyway, and the exception is explicit in
# .gitignore.
for pkg in "${INTENDED_PACKAGES[@]}"; do
    probe="packages/$pkg/Package.resolved"
    if git ls-files --error-unmatch "$probe" >/dev/null 2>&1; then
        continue
    fi
    if ! is_ignored "$probe"; then
        fail "(b2) generated Package.resolved under intended package '$pkg' is NOT ignored: $probe"
    fi
done

brand_new_probe="packages/__gitignore_probe_new_pkg__/Sources/Foo.swift"
if ! is_ignored "$brand_new_probe"; then
    fail "(c) brand-new, never-opened package directory is NOT ignored: $brand_new_probe"
fi

control_probe="packages/$NON_INTENDED_CONTROL/Sources/__gitignore_probe__.swift"
if ! is_ignored "$control_probe"; then
    fail "(c) known local-only package '$NON_INTENDED_CONTROL' is NOT ignored: $control_probe"
fi

# --- (d) tracked files and the un-ignore lines agree ---
# The .gitignore un-ignore rules never change which files are already
# tracked — they only change which NEW files git would pick up. Two checks
# that do not depend on the exact file list, so adding a file to a tracked
# package never turns this red (#286):
#   (d1) no tracked file under packages/ is matched by the ignore rules
#        (it would only be tracked because it was added before a rule
#        started to ignore it, or with `git add -f`);
#   (d2) the packages that have tracked files are exactly the packages that
#        .gitignore opens with a `!packages/<pkg>/` line — no tracked
#        package without a line, no line without tracked files.
if ! IGNORED_TRACKED=$(git ls-files -ci --exclude-standard packages/); then
    fail "(d1) git ls-files -ci --exclude-standard packages/ failed"
elif [ -n "$IGNORED_TRACKED" ]; then
    fail "(d1) tracked files under packages/ are matched by the ignore rules:"
    printf '%s\n' "$IGNORED_TRACKED" >&2
fi

OPENED_PACKAGES=$(sed -nE 's#^!packages/([^/*]+)/$#\1#p' "$ROOT/.gitignore" | sort -u)
TRACKED_PACKAGES=$(printf '%s\n' "${INTENDED_PACKAGES[@]}" | sort -u)
if [ "$OPENED_PACKAGES" != "$TRACKED_PACKAGES" ]; then
    fail "(d2) packages with tracked files differ from the \`!packages/<pkg>/\` lines in .gitignore (< lines only, > tracked only)"
    diff <(echo "$OPENED_PACKAGES") <(echo "$TRACKED_PACKAGES") >&2 || true
fi

if [ "$FAIL" -ne 0 ]; then
    exit 1
fi

echo "PASS: packages/* un-ignore rules track exactly the intended packages, nothing more, nothing less"
