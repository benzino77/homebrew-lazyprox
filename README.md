# Homebrew Tap for LazyProx

Homebrew formulae for [LazyProx](https://github.com/benzino77/lazyprox) — a simple TUI manager
for Proxmox nodes, LXC containers and QEMU virtual machines.

## Install

This tap is not an official Homebrew tap, so Homebrew requires it to be trusted before its
formulae can be loaded (see [Tap Trust](https://docs.brew.sh/Tap-Trust)).

The fully qualified name trusts only the `lazyprox` formula:

```sh
brew install benzino77/lazyprox/lazyprox
```

Alternatively, tap the repository first and install by short name:

```sh
brew tap benzino77/lazyprox
brew trust --formula benzino77/lazyprox/lazyprox
brew install lazyprox
```

> [!NOTE]
> The first installation builds LazyProx from source. LazyProx uses Rust-based Python
> build tooling (`uv_build`), so Homebrew installs `rust` as a build-only dependency and
> the install can take several minutes. Once this repository publishes bottles (see below),
> installs become much faster.

### Brewfile

```ruby
tap "benzino77/lazyprox", trusted: { formula: "lazyprox" }
brew "lazyprox"
```

### Upgrade and uninstall

```sh
brew update && brew upgrade lazyprox
brew uninstall lazyprox
brew untap benzino77/lazyprox
```

## Usage

LazyProx reads its configuration from `$XDG_CONFIG_HOME/lazyprox/config.toml`
(usually `~/.config/lazyprox/config.toml`), or from a path given with `-c`:

```sh
lazyprox
lazyprox -c /path/to/config.toml
```

A [Nerd Font](https://www.nerdfonts.com/) family font is recommended for the best TUI experience.

## Repository layout

```text
Formula/lazyprox.rb                  The LazyProx formula
scripts/update-formula.sh            Manual "bump everything" helper
.github/workflows/autobump.yml       Daily PyPI check for new releases -> PR
.github/workflows/tests.yml          brew test-bot on pushes and pull requests
.github/workflows/publish.yml        Manual brew pr-pull to publish bottles
.github/dependabot.yml               Keeps the GitHub Actions versions updated
```

## Maintenance: staying in sync with LazyProx

### Automatic version updates (the normal case)

LazyProx is published on [PyPI](https://pypi.org/project/lazyprox/), and the formula's
`livecheck` tracks it. The `brew bump` workflow (`.github/workflows/autobump.yml`) runs every
day; when a new version appears on PyPI, it opens a pull request that bumps the `url` and
`sha256` in `Formula/lazyprox.rb`. Every pull request is validated by
`.github/workflows/tests.yml`, which builds and tests the formula with `brew test-bot` on
macOS and Linux.

To release a new version, simply **review and merge the autobump pull request**.
Users then get it with `brew update && brew upgrade lazyprox`.

`brew bump` and `brew livecheck` both rely on the `livecheck` block in the formula; revisit
it if the upstream package ever moves off PyPI.

### Manual update (needed when LazyProx changes its dependencies)

`brew bump` only updates the version snapshot (URL and checksum). When a new LazyProx
release changes its Python dependencies (or you want to refresh the pinned dependency
versions), run:

```sh
./scripts/update-formula.sh
```

The script finds the latest version on PyPI, updates `url`/`sha256`, regenerates all
resource stanzas with `brew update-python-resources`, and runs `brew style`. Use
`--version X.Y.Z` to target a specific release; see `./scripts/update-formula.sh --help`.

The same steps by hand, directly on this checkout (no tapping needed):

```sh
brew update-python-resources --ignore-main-package-cooldown ./Formula/lazyprox.rb
brew style ./Formula/lazyprox.rb
```

`--ignore-main-package-cooldown` is the one third-party-tap-only option we rely on: it lets
resource regeneration pick up a LazyProx version published less than a day ago, while its
dependencies still respect Homebrew's release cooldown.

Full audit, build and test run in CI on every push and pull request. To reproduce that
locally with a tapped checkout:

```sh
brew audit --strict --online benzino77/lazyprox/lazyprox
brew reinstall --build-from-source benzino77/lazyprox/lazyprox
brew test benzino77/lazyprox/lazyprox
```

(Run `brew update` first so the tapped clone matches the pushed commit. `brew audit` and
`brew test` only accept tapped formulae, so smoke-test uncommitted changes with
`brew install --build-from-source ./Formula/lazyprox.rb` instead.)

### Checklist for a new LazyProx release

1. Publish the release to PyPI (upstream CI does this as part of releasing).
2. Merge the autobump PR (or run `./scripts/update-formula.sh` to bump and refresh
   everything at once).
3. If `pyproject.toml` in the new release lists different dependencies, regenerate the
   resources with `brew update-python-resources` and commit the difference.
4. If a newly added dependency needs native build tooling (Rust, a C library, etc.),
   check how homebrew-core handles it and add the corresponding build dependencies.
5. If homebrew-core moves to a newer Python, update `depends_on "python@3.x"` to match
   (LazyProx requires Python >= 3.13).
6. Push and let `brew test-bot` run; optionally publish bottles with the `brew pr-pull`
   workflow.

### How the formula is built

- The formula installs the LazyProx sdist from PyPI (`files.pythonhosted.org`), pinned by
  `url`/`sha256`. `livecheck` uses the `:pypi` strategy, so `brew bump` and
  `brew livecheck` track releases published to PyPI.
- The formula uses Homebrew's standard Python virtualenv layout
  (`virtualenv_install_with_resources`); every runtime dependency is pinned as a `resource`
  with its checksum. Run `brew update-python-resources` to refresh them.
- `pydantic` (and its native `pydantic-core` extension) is provided by the homebrew-core
  formula via `depends_on "pydantic" => :no_linkage`, instead of being compiled from source
  as a resource — the same pattern homebrew-core uses for its own Python applications.
  The `pypi_packages exclude_packages: "pydantic"` stanza keeps it out of the generated
  resources; its Python packages are exposed to the virtualenv automatically.
- `rust` is a build-only dependency because the `uv_build` PEP 517 backend must be compiled
  from source (Homebrew builds Python build backends from sdists).
- The `test` block verifies the CLI runs (`lazyprox --help`) and that a missing
  configuration file produces the expected clean error instead of a crash.

### Bottles (optional, recommended)

`.github/workflows/publish.yml` can publish pre-built bottles for fast installs, using
Homebrew's standard `brew pr-pull` flow: open the **brew pr-pull** workflow
and pass the pull request number (see the comments at the top of that workflow). The
autobump PR itself already builds bottles as test artifacts, so pulling them afterwards is
a one-click action.
