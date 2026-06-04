# rbenv-fuzzy-version

An [rbenv](https://github.com/rbenv/rbenv) plugin that resolves a **partial** version in `.ruby-version` (or `RBENV_VERSION`) to the highest **installed** version that matches it.

| `.ruby-version` | installed versions | resolves to |
| --------------- | ------------------ | ----------- |
| `3.4`           | 3.4.5, 3.4.7        | `3.4.7`     |
| `ruby-3.4`      | 3.4.5, 3.4.7        | `3.4.7`     |
| `3`             | 3.0.4, 3.2.3, 3.4.7 | `3.4.7`     |

No more bumping every project's `.ruby-version` to a new patch release - pin to `3.4` and get whatever `3.4.x` you actually have installed.

## How it works

rbenv resolves the active version through `rbenv version-name`, which reads the requested version, runs every `version-name` hook, and *then* checks that the version is installed. This plugin installs a `version-name` hook that rewrites the requested version to a concrete installed one before that check, so it applies everywhere rbenv resolves a version: `rbenv version`, the shims, `rbenv exec`, `bundle`, editors, etc.

Matching rules:

- **Fallback only.** If the requested version is actually installed (with or without a `ruby-` prefix), it is used as-is - an exact pin is never reinterpreted.
- **Component-aware prefix.** A spec matches a version when the version equals it or begins with `spec.`. So `3.4` matches `3.4.7` but **not** `3.41.0`, and `3` matches any `3.x`.
- **Highest wins.** Among matches, the highest version is chosen, using `sort -V` where available (modern macOS BSD `sort` and GNU `sort`) with a field-numeric fallback for older `sort` builds.
- **`ruby-` prefix** is stripped before matching, so `ruby-3.4` behaves like `3.4`.
- **Releases preferred.** A plain version (`3.4.7`) or an MRI patch level (`1.9.3-p551`) is treated as a release and always beats a prerelease of the same version (`3.5.0-preview1`, `2.0.0-rc1`) or an engine build. So `1.9` resolves to `1.9.3-p551`, not `1.9.3-rc1`. Prereleases/engines win only when nothing released matches.
- **No match → no change.** If nothing matches, rbenv prints its usual `version not installed` error.

## Installation

Clone into rbenv's `plugins` directory:

```sh
git clone https://github.com/tomclark/rbenv-fuzzy-version.git \
  "$(rbenv root)/plugins/rbenv-fuzzy-version"
```

That's it - open a new shell (or run `rbenv rehash`) and partial versions resolve automatically. The plugin is pure Bash with no Ruby dependency and works with both GNU and BSD/macOS `sort`.

## Usage

```sh
echo "3.4" > .ruby-version
rbenv version          # => 3.4.7 (set by …/.ruby-version)
ruby -v                # => ruby 3.4.7 …
```

Equivalent for a shell-local or global version:

```sh
RBENV_VERSION=3.4 ruby -v
```

## Uninstallation

```sh
rm -rf "$(rbenv root)/plugins/rbenv-fuzzy-version"
```

## Tests

```sh
bash test/fuzzy_test.sh        # focused unit cases
bash test/install_l_test.sh    # exhaustive, driven by `rbenv install -L`
```

Both suites source the hook exactly as rbenv does (under `set -e`, against a throwaway versions tree).

- `fuzzy_test.sh` covers prefix matching, the `ruby-` prefix, component boundaries, exact-pin passthrough, release-vs-prerelease ordering, and the no-match case.
- `install_l_test.sh` treats **every** definition from `rbenv install -L` (~700 Rubies, including legacy patch levels, prereleases, and alternative engines) as installed, then checks the hook against an independent oracle for every exact name, every `ruby-`-prefixed name, and every distinct major / major.minor prefix - and drives a sample through the real `rbenv version-name`. It falls back to a bundled sample list when rbenv is unavailable (e.g. CI).

## License

MIT - see [LICENSE](LICENSE).
