#!/usr/bin/env bash
# Tests for the rbenv-fuzzy-version hook.
#
# The hook is sourced exactly as rbenv-version-name sources it: with `set -e`
# active and RBENV_ROOT / RBENV_VERSION set. Each case runs in a subshell with
# a throwaway versions tree so cases cannot leak state into each other.

set -u

HOOK="$(cd "$(dirname "$0")/.." && pwd)/etc/rbenv.d/version-name/fuzzy.bash"
TESTS=0
FAILS=0

# resolve <root> <input> [installed...]
# Builds a fake RBENV_ROOT/versions tree from the trailing args, sources the
# hook under `set -e`, and echoes the resulting RBENV_VERSION.
resolve() {
  local root input
  root="$1"; input="$2"; shift 2
  local v
  for v in "$@"; do mkdir -p "$root/versions/$v"; done
  (
    set -e
    export RBENV_ROOT="$root"
    export RBENV_VERSION="$input"
    # shellcheck disable=SC1090
    source "$HOOK"
    printf '%s' "$RBENV_VERSION"
  )
}

# assert <description> <input> <expected> [installed...]
assert() {
  local desc="$1" input="$2" expected="$3"; shift 3
  local root got
  root="$(mktemp -d)"
  got="$(resolve "$root" "$input" "$@")"
  rm -rf "$root"
  TESTS=$((TESTS + 1))
  if [ "$got" = "$expected" ]; then
    printf 'ok   - %s\n' "$desc"
  else
    FAILS=$((FAILS + 1))
    printf 'FAIL - %s\n        input=%q expected=%q got=%q\n' "$desc" "$input" "$expected" "$got"
  fi
}

REAL="2.7.5 2.7.8 3.0.4 3.1.1 3.2.3 3.3.3 3.4.7 4.0.2"

assert "minor prefix picks highest patch"        "3.4"        "3.4.7"  $REAL
assert "ruby- prefix is stripped and matched"    "ruby-3.4"   "3.4.7"  $REAL
assert "major prefix picks highest in series"    "3"          "3.4.7"  $REAL
assert "different major prefix"                  "4"          "4.0.2"  $REAL
assert "exact installed version is preserved"    "3.2.3"      "3.2.3"  $REAL
assert "exact full match not reinterpreted"      "3.4.7"      "3.4.7"  $REAL
assert "no match leaves input untouched"         "9.9"        "9.9"    $REAL
assert "system is never touched"                 "system"     "system" $REAL
assert "empty is never touched"                  ""           ""       $REAL

# Component-boundary: 3.4 must not match 3.41.x
assert "boundary: 3.4 does not match 3.41.0"     "3.4"        "3.4"    "3.41.0"
assert "boundary: prefers 3.4.7 over 3.41.0"     "3.4"        "3.4.7"  3.41.0 3.4.7

# Prereleases lose to stable, but win when they are the only match.
assert "stable beats prerelease"                 "3.5"        "3.5.1"  3.5.0-preview1 3.5.1
assert "prerelease used when only match"         "3.6"        "3.6.0-preview1" "3.6.0-preview1"

# Legacy MRI patch levels count as releases and beat rc/preview of same version.
assert "highest patch level wins"                "1.9"        "1.9.3-p551" 1.9.3-p125 1.9.3-p551
assert "patch level beats rc"                    "2.0"        "2.0.0-p648" 2.0.0-rc1 2.0.0-p648
assert "patch level beats preview"               "1.8"        "1.8.7-p374" 1.8.7-preview1 1.8.7-p72 1.8.7-p374

echo "---"
echo "$((TESTS - FAILS))/$TESTS passed"
[ "$FAILS" -eq 0 ]
