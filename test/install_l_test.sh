#!/usr/bin/env bash
# Comprehensive test driven by the full `rbenv install -L` definition list.
#
# It treats EVERY installable definition as "installed", then checks the hook
# resolves a large battery of queries the same way an independent oracle does:
#
#   * every definition queried verbatim            -> preserved (fallback only)
#   * every `ruby-`-prefixed definition            -> preserved
#   * every distinct major.minor prefix (CRuby)    -> highest matching release
#   * every distinct major prefix (CRuby)          -> highest matching release
#   * `ruby-<major.minor>` for each prefix         -> same as the bare prefix
#
# The oracle (Python) reimplements the matching/stable/fallback rules
# independently; both it and the hook use the system `sort -V` as the agreed
# definition of "highest version". A bundled sample is used when `rbenv
# install -L` is unavailable so the suite still runs offline.

set -u

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
HOOK="$ROOT_DIR/etc/rbenv.d/version-name/fuzzy.bash"

# ---- gather definitions -----------------------------------------------------
DEFS_FILE="$(mktemp)"
if command -v rbenv >/dev/null 2>&1 && command rbenv install -L >"$DEFS_FILE" 2>/dev/null && [ -s "$DEFS_FILE" ]; then
  echo "Using $(wc -l <"$DEFS_FILE" | tr -d ' ') definitions from \`rbenv install -L\`."
else
  echo "rbenv install -L unavailable; using bundled sample."
  cat >"$DEFS_FILE" <<'EOF'
1.8.7-p72
1.8.7-p374
1.9.3-p9
1.9.3-p125
1.9.3-p551
2.7.0
2.7.8
3.0.4
3.4.0-preview1
3.4.5
3.4.7
jruby-9.4.0.0
truffleruby+graalvm-24.2.1
EOF
fi

# ---- build the fake versions tree -------------------------------------------
RBENV_TREE="$(mktemp -d)"
mkdir -p "$RBENV_TREE/versions"
while IFS= read -r def; do
  [ -n "$def" ] || continue
  mkdir -p "$RBENV_TREE/versions/$def"
done <"$DEFS_FILE"

# ---- ask the hook (sourced exactly as rbenv-version-name does) --------------
hook_resolve() {
  (
    set -e
    export RBENV_ROOT="$RBENV_TREE"
    export RBENV_VERSION="$1"
    # shellcheck disable=SC1090
    source "$HOOK"
    printf '%s' "$RBENV_VERSION"
  )
}

# ---- build the query battery + oracle expectations (Python) -----------------
# Emits TAB-separated "query<TAB>expected" lines.
PLAN_FILE="$(mktemp)"
python3 - "$DEFS_FILE" >"$PLAN_FILE" <<'PY'
import subprocess, sys, re

defs = [l.strip() for l in open(sys.argv[1]) if l.strip()]
installed = set(defs)

# A released version: plain numeric (3.4.7) or an MRI patch level (1.9.3-p551).
RELEASED = re.compile(r"^[0-9.]+-p[0-9]+$")
def is_released(v):
    return "-" not in v or RELEASED.match(v) is not None

def vmax(pool):
    # The spec's "highest version" == the system `sort -V` order's last line.
    out = subprocess.run(["sort", "-V"], input="\n".join(pool),
                         capture_output=True, text=True).stdout.splitlines()
    return out[-1] if out else ""

def resolve(query):
    q = query[5:] if query.startswith("ruby-") else query
    # Fallback only: an installed exact version (with/without ruby-) is kept.
    if query in installed or q in installed:
        return query
    matches = [v for v in installed if v == q or v.startswith(q + ".")]
    if not matches:
        return query
    stable = [v for v in matches if is_released(v)]
    return vmax(stable if stable else matches)

queries = []
queries += defs                      # exact, verbatim
queries += ["ruby-" + d for d in defs]  # exact, ruby- prefixed

# CRuby numeric prefixes only (the plugin's domain): names beginning with a digit.
majors, minors = set(), set()
for d in defs:
    if not d[:1].isdigit():
        continue
    parts = d.split(".")
    if parts[0].isdigit():
        majors.add(parts[0])
    if len(parts) >= 2 and parts[0].isdigit() and parts[1].split("-")[0].isdigit():
        minors.add(parts[0] + "." + parts[1].split("-")[0])

for p in sorted(majors) + sorted(minors):
    queries.append(p)
    queries.append("ruby-" + p)

seen = set()
for query in queries:
    if query in seen:
        continue
    seen.add(query)
    print(query + "\t" + resolve(query))
PY

# ---- run the battery --------------------------------------------------------
TOTAL=0
FAILS=0
FAIL_SAMPLES=""
while IFS=$'\t' read -r query expected; do
  TOTAL=$((TOTAL + 1))
  got="$(hook_resolve "$query")"
  if [ "$got" != "$expected" ]; then
    FAILS=$((FAILS + 1))
    if [ "$FAILS" -le 20 ]; then
      FAIL_SAMPLES+=$'\n'"  query=$query expected=$expected got=$got"
    fi
  fi
done <"$PLAN_FILE"

echo "Checked $TOTAL queries against the hook."
if [ "$FAILS" -gt 0 ]; then
  echo "FAILURES: $FAILS$FAIL_SAMPLES"
fi

# ---- integration sample: drive REAL rbenv version-name ----------------------
# Proves the hook works in situ, not just when sourced standalone.
INTEG_FAILS=0
if command -v rbenv >/dev/null 2>&1; then
  echo "--- integration: real \`rbenv version-name\` ---"
  workdir="$(mktemp -d)"
  for query in 3.4 ruby-3.2 3 2.7 1.9; do
    expected="$(awk -F'\t' -v q="$query" '$1==q{print $2; exit}' "$PLAN_FILE")"
    [ -n "$expected" ] || continue
    echo "$query" >"$workdir/.ruby-version"
    got="$(cd "$workdir" && RBENV_ROOT="$RBENV_TREE" \
            RBENV_HOOK_PATH="$ROOT_DIR/etc/rbenv.d:${RBENV_HOOK_PATH:-}" \
            command rbenv version-name 2>/dev/null || true)"
    if [ "$got" = "$expected" ]; then
      printf '  ok   - %-10s -> %s\n' "$query" "$got"
    else
      INTEG_FAILS=$((INTEG_FAILS + 1))
      printf '  FAIL - %-10s expected=%s got=%s\n' "$query" "$expected" "$got"
    fi
  done
  rm -rf "$workdir"
fi

# ---- cleanup ----------------------------------------------------------------
rm -rf "$RBENV_TREE"
rm -f "$DEFS_FILE" "$PLAN_FILE"

echo "---"
echo "$((TOTAL - FAILS))/$TOTAL hook checks passed; $INTEG_FAILS integration failures."
[ "$FAILS" -eq 0 ] && [ "$INTEG_FAILS" -eq 0 ]
