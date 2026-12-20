# Contributing to Caelestia

We're glad you're here! This guide covers everything you need to start contributing.

## Quick start

```bash
git clone https://github.com/caelestia-kde/caelestia ~/caelestia-kde
cd ~/caelestia-kde
bash scripts/setup.sh  # Full install - do this at least once
```

Make your changes in the cloned repo, test them (see below), then open a PR. That's it.

## What makes a good PR?

> [!WARNING]
> Only PRs to **dev** branch are accepted!

- **One thing at a time.** If you have three features, send three PRs - it's much faster to review.
- **Keep your personal config out.** Don't include your wallpaper path, custom keybinds, or local settings.
- **Experimental features off by default.** If it's flashy or niche, add a config toggle and default it to `false`.
- **Big ideas? Open an issue first.** It saves you from writing code we might not be able to accept.
- **Use a conventional PR title.** Start with `major`, `feat`, `fix`, `perf`, `docs`, `refactor`, `test`, `build`, `ci`, `chore`, `style` or `revert`, optionally with a lowercase scope - for example `fix(launcher): stop duplicate results`. Release notes group `major`, `feat`, `perf` and `fix` commits by these prefixes.
- **Link the related issue.** Write a `Refs` reference (for example `Refs #123`) in the PR body, or tick **No issue applies** for a small fix or maintenance change. GitHub closing keywords only take effect on the default branch, so `dev` PRs use `Refs` and the issue is closed separately.
- **Mark dependent PRs.** If another PR needs to merge first, add a line such as `Depends on: #123` (or `Blocked by: #123`) in the PR body. While #123 is open the PR carries `blocked: dependency`, which the `blocked-label` check rejects; the label is removed automatically when #123 closes or merges.
- **Show your testing.** Fill in `What does this change?` and `How did you test it?`, and select the matching `Type`.

## Issues and triage

Choose the issue form that matches the request: **Bug report**, **Help and support**, **Feature request** or **Crash report**. Before filing, check `docs/TROUBLESHOOTING.md` and search existing issues.

Use [Discussions](https://github.com/caelestia-kde/caelestia/discussions) for open-ended questions or early ideas. Report security vulnerabilities privately through [SECURITY.md](SECURITY.md), not in a public issue.

Issue types are set automatically from the form or title:

| Type | Meaning |
| --- | --- |
| `bug` | Something isn't working |
| `feature` | New feature or request |
| `task` | Help and support requests, or anything the classifier cannot place |

Labels:

| Label | Meaning |
| --- | --- |
| `bug`, `feature`, `docs` | Pull request type, applied automatically from the PR title prefix (pull requests do not have issue types) |
| `needs triage` | Not yet reviewed by a maintainer; removed once triaged |
| `priority: high`, `priority: normal`, `priority: low` | Maintainer-assigned priority |
| `need more info`, `blocked` | Waiting on the reporter or another change |
| `blocked: dependency` | Applied automatically while a PR named by `Depends on:` / `Blocked by:` in the PR body is open; removed when it merges or closes |
| `fix before release`, `merge before release` | Release-blocking work |
| `duplicate`, `invalid`, `wontfix` | Resolved without a code change |
| `good first issue`, `help wanted` | Open for community contribution |
| `spam`, `ai-generated` | Applied by the moderator bot |

## Where stuff lives

| Area | Directory | Tech |
| ------ | ----------- | ------ |
| Shell UI (launcher, bar, notifications, etc.) | `shell/` | QML + Quickshell |
| Lock screen greeter (Plasma 6 shell) | `src/kde/shells/caelestia.desktop/` | QML + KDE ScreenLocker |
| KWin plugin (window management, shortcuts) | `shell/plugin/` | C++ |
| TUI installer | `installer/tui/` | C++ |
| Installer theme & menus | `installer/data/theme.json`, `installer/data/menu.json` | JSON |
| Install step scripts | `scripts/` | Bash |
| User-facing update scripts | `src/bin/` | Bash |

## Development workflow

### For QML / shell changes

Edit files in `~/.config/quickshell/caelestia/`. Restart the shell.

```bash
# Restart the shell cleanly
~/.config/quickshell/caelestia/scripts/restart_shell.sh

# View live logs
caelestia-shell-ipc log
```

**Editor setup:**

- Run `touch ~/.config/quickshell/caelestia/.qmlls.ini` for QML language server support
- In VS Code, install the "Qt Qml" extension and set the `qmlls` path to `/usr/bin/qmlls6`

### For C++ plugin changes

```bash
bash scripts/08-build-shell.sh   # Recompiles and installs the plugins
bash shell/scripts/restart_shell.sh  # Restart to pick up the new .so
```

`08-build-shell.sh` is the install path. To iterate without installing, use the
presets in `shell/CMakePresets.json`:

```bash
cd shell
cmake --preset dev        # clang, RelWithDebInfo, ccache, mold or lld when installed
cmake --build --preset dev
```

The presets build with clang because it compiles this tree in about 40 % of the
time gcc takes. `08-build-shell.sh` and the `package` preset stay on gcc so a
local build matches what distribution packages ship.

For the fastest compile, `dev-fast` drops optimisation to `-O0`; it builds in
about 60 % of the time `dev` takes and is meant for iterating, never for timing
the shell. Measured cold builds of this tree: gcc `-O2` 280 s, clang `-O2` 113 s,
clang `-O0` 69 s.

`ci`, `package`, `sanitizers` and `tidy` are the configurations CI uses; they
match the install layouts and offline settings the workflows pass. CI restores a
`ccache` directory around each build job, so a rerun compiles only what changed:
the `source` and `package` builds in `build-parity` take ~185 s and ~19 s cold,
and ~19 s each once the cache is warm.

The compiler cache is `ccache` when installed, then `sccache`. Point
`CAELESTIA_COMPILER_CACHE` at either binary to be explicit, and export
`SCCACHE_BUCKET`, `SCCACHE_WEBDAV_ENDPOINT` or `SCCACHE_REDIS` when using
`sccache` so a build on one machine can serve another.

The build keeps one core free and runs at a lower priority so the session stays
usable. Set `CAELESTIA_BUILD_JOBS` to override the job count.

### For Lock screen changes

The lock screen is a native KDE Plasma 6 shell package located in `src/kde/shells/caelestia.desktop/`.

```bash
# Copy the files to the local Plasma shells directory
mkdir -p ~/.local/share/plasma/shells/
cp -r src/kde/shells/caelestia.desktop ~/.local/share/plasma/shells/

# Set the shell package (if not already set)
kwriteconfig6 --file plasmashellrc --group "Shell" --key "ShellPackage" "caelestia.desktop"

# Test the lock screen safely in an interactive window (without locking your session)
/usr/lib/kscreenlocker_greet --testing
```

### For installer changes

```bash
cmake -B installer/build -S installer/tui && cmake --build installer/build   # Compile
./installer/build/caelestia-install "$PWD"    # Run from the repo root (use with care!)
```

The installer reads `installer/data/theme.json` and `installer/data/menu.json`
relative to its bundle directory, which is the executable's own directory unless
you pass one as the first argument. That is why the run above passes `$PWD`;
`setup.sh` copies the binary to the repo root instead, where no argument is
needed.

Adding, removing or reordering a step means bumping `installer/data/tui.version`.
The step table is compiled into the TUI binary, and `scripts/setup.sh` keys on that
number alone: it downloads the prebuilt binary published for the version, and
otherwise reuses a local binary whose stamp matches it. Both paths can hand you a
binary built before your change, and then the new step silently never runs on a
fresh install. Bumping makes the prebuilt lookup miss, so the installer compiles
the tree instead, and the next release publishes the matching binary.

### For translation changes

```bash
tools/update-translations.sh          # refresh every catalog
tools/update-translations.sh es       # start a new one (Spanish here)
```

Translate `shell/translations/caelestia_<code>.ts`, rebuild the shell, then pick
the language in Nexus -> Language & region.

### For creating plugins

Head to [plugins](https://github.com/caelestia-kde/plugins) for the plugin templates and guidelines.

## Review policy

Pull requests to `dev` need one approving review from a maintainer. Maintainers
may merge their own pull requests.

Changes to `.github/`, `scripts/`, `installer/`, `src/bin/`,
`shell/scripts/`, `update.sh`, `uninstall.sh`, `Makefile`, `requirements-ci.txt`,
`crowdin.yml`, or the shell build files need approval from a member of the
`@caelestia-kde/maintainers` team. Approvals are dismissed when new commits are
pushed, and review threads must be resolved before merging.

Releases are promoted from a `Release/*` branch created from `dev` into `main`.
Release pull requests need one approving review from a maintainer other than the
author. Because GitHub does not allow an author to approve their own pull
request, the maintainer who opened the release merges it once the other
maintainer approves.

## CI checks

Pull requests to `dev` and `main` must pass the required `blocked-label`,
`pr-gate`, and `validate-gate` checks. `pr-gate` covers PR metadata and the
target-branch policy. The `validate-gate` check aggregates the Validate workflow:
always-on Python/QML/shell lint, Bash tests, and change-filtered heavy builds
(Arch shell builds, clang-tidy, sanitizers, runtime smoke and installer builds).
Changes under `.github/`, the `Makefile` or `.gitmodules` run the full set.

Run the same checks locally with:

```bash
make test-repo       # Python integrity and workflow policy tests
make check-python    # flake8
make check-shell     # bash -n + shellcheck
make check-qml       # QML convention, syntax and import checks
make test-bash       # Bash test suite
```

The full suite also runs on pushes to `main`/`dev`, on the merge queue
(`merge_group`), and weekly on a schedule. Heavy jobs are skipped for unrelated
changes so docs-only pull requests stay fast.

Releases are built from `main` only. The `publish` job runs in the protected
`release` environment, refuses to move an existing tag or modify an existing
release, and attaches SLSA build provenance to the release artifacts. Verify a
downloaded artifact with `gh attestation verify <file> --repo caelestia-kde/caelestia`.

Actions are pinned to commit SHAs and Python CI tools to hashed versions in
`requirements-ci.txt`; Dependabot updates both. Container image digests live in
the workflow `container:` lines and are refreshed deliberately with the image
tag kept in the trailing comment.

Please report suspected vulnerabilities privately as described in
[SECURITY.md](SECURITY.md), not in a public issue.

## Code style (the short version)

**QML:**

- Spaces between operators: `if (condition) {` not `if(condition){`
- Prefer early returns: `if (!ok) return;` over deep nesting
- Group related properties with blank lines
- Import order: QtQuick -> Qt -> Quickshell -> Caelestia -> qs.components -> qs.services -> qs.modules
- Run `python3 shell/scripts/qml-lint-conventions.py` - it catches most issues

**Shell scripts:**

- Use `set -euo pipefail` at the top
- Prefer `[[ ]]` over `[ ]`
- Quote variables: `"$VAR"` not `$VAR`
- Run `shellcheck` on your scripts

## Security

- When calling shell commands from QML, pass arguments as an array - never
  concatenate strings:

  ```js
  // Good
  Quickshell.execDetached(["bash", "-c", "echo \"$1\"", "--", myVar])
  // Bad
  Quickshell.execDetached(["bash", "-c", "echo " + myVar])
  ```

- Use `Paths.runtimeTemp("filename")` for temporary files - not hardcoded `/tmp/` paths.

## Architecture docs

- [Blur architecture](/docs/architecture/blur_architecture.md) - KWin background blur via `BlurMask` surface regions
- [KWin port architecture](/docs/architecture/kwin_port_architecture.md) - C++ plugin design and QML APIs
- [Lock screen architecture](/docs/architecture/lockscreen_architecture.md) - native Plasma 6 greeter design and component structure
- [Shortcut system architecture](/docs/architecture/shortcut_architecture.md) - how key sequences reach Caelestia actions
- [Troubleshooting](/docs/TROUBLESHOOTING.md) - known failure modes and repair commands
- [Upstream sync](/docs/upstream-sync.md) - process for syncing `shell/` with `caelestia-dots/shell`

## Stuck?

Open a [Discussion](https://github.com/caelestia-kde/caelestia/discussions) or ask in an issue - we're happy to help.
