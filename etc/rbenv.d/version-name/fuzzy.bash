# rbenv-fuzzy-version
#
# Resolves a partial `.ruby-version` / RBENV_VERSION spec to the highest
# installed version that matches it. e.g. `3.4` (or `ruby-3.4`) -> `3.4.7`.
#
# This file is sourced by `rbenv-version-name` AFTER it reads the requested
# version but BEFORE it checks whether that version is installed, so mutating
# RBENV_VERSION here transparently affects `rbenv version`, shims, `rbenv exec`,
# and everything else that resolves the active version.

# Skip when there is nothing to resolve.
if [ -n "$RBENV_VERSION" ] && [ "$RBENV_VERSION" != "system" ]; then

  # Fallback only: never override a version that is actually installed,
  # with or without the conventional `ruby-` prefix.
  if [ ! -d "${RBENV_ROOT}/versions/${RBENV_VERSION}" ] &&
     [ ! -d "${RBENV_ROOT}/versions/${RBENV_VERSION#ruby-}" ] &&
     [ -d "${RBENV_ROOT}/versions" ]; then

    _fuzzy_query="${RBENV_VERSION#ruby-}"

    # Print installed version names that match _fuzzy_query at a component
    # boundary: the name must equal the query, or begin with "query." so that
    # `3.4` matches `3.4.7` but not `3.41.0`, and `3` matches any `3.x`.
    #
    # With want_stable=1, only released versions are emitted: a plain numeric
    # version (`3.4.7`) or an MRI patch level (`1.9.3-p551`). Prereleases and
    # engine builds (`3.4.0-preview1`, `2.0.0-rc1`, `jruby-...`) are skipped so
    # a real release always wins; they are considered only when nothing
    # released matches.
    _fuzzy_collect() {
      local want_stable="$1" dir name
      for dir in "${RBENV_ROOT}/versions"/*/; do
        [ -d "$dir" ] || continue
        name="${dir%/}"
        name="${name##*/}"
        case "$name" in
          "$_fuzzy_query" | "$_fuzzy_query".*) ;;
          *) continue ;;
        esac
        if [ "$want_stable" = "1" ] &&
           [[ "$name" == *-* ]] &&
           [[ ! "$name" =~ ^[0-9.]+-p[0-9]+$ ]]; then
          continue
        fi
        printf '%s\n' "$name"
      done
    }

    # Highest version last. Prefer `sort -V` (correct for patch levels and
    # prereleases, and supported by modern macOS BSD sort and GNU sort); fall
    # back to a field-numeric sort on ancient `sort` builds that lack `-V`.
    _fuzzy_vsort() {
      if sort -V </dev/null >/dev/null 2>&1; then
        sort -V
      else
        sort -t. -k1,1n -k2,2n -k3,3n
      fi
    }

    # Take the highest stable match; only fall back to prereleases/engines if
    # no stable version matches.
    _fuzzy_match="$(_fuzzy_collect 1 | _fuzzy_vsort | tail -n 1)"
    if [ -z "$_fuzzy_match" ]; then
      _fuzzy_match="$(_fuzzy_collect 0 | _fuzzy_vsort | tail -n 1)"
    fi

    # Leave RBENV_VERSION untouched on no match, so rbenv emits its usual
    # "version not installed" error.
    if [ -n "$_fuzzy_match" ]; then
      RBENV_VERSION="$_fuzzy_match"
    fi

    unset -f _fuzzy_collect _fuzzy_vsort
    unset _fuzzy_query _fuzzy_match
  fi
fi
