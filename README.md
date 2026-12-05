<p align="center">

$$
\begin{matrix}
\color{#D2691E}{\text{         ┌─────────┐ ឵឵  ឵឵  ឵឵}}\kern{125pt}\color{#D2691E}{\text{ ឵឵ ឵឵  ឵឵ ┌─────────┐}}\text{} \\
\color{#D2691E}{\text{       ──────│}}\kern{14pt}\color{#ADD8E6}{\text{[▓▓▓▓▓▓▓▓░░░░░]}}\kern{14pt}\color{#D2691E}{\text{│──────}} \\
\color{#D2691E}{\text{ ─────────── │}}\quad\kern{16pt}\color{#5af78e}{\text{𝗧Ξ𝗥𝗠𝗨𝗫}}\kern{10pt}\color{#5af78e}{\text{𝗝Ξ𝗡𝗞}}\kern{16pt}\quad\color{#D2691E}{\text{│ ───────────}} \\
\color{#D2691E}{\text{ ─────────── │}}\kern{14pt}\color{#5af78e}{\text{𝗖}}\kern{10pt}\color{#5af78e}{\text{𝗟}}\kern{10pt}\color{#5af78e}{\text{𝗘}}\kern{10pt}\color{#5af78e}{\text{𝗔}}\kern{10pt}\color{#5af78e}{\text{𝗡}}\kern{10pt}\color{#5af78e}{\text{𝗘}}\kern{10pt}\color{#5af78e}{\text{𝗥}}\kern{14pt}\color{#D2691E}{\text{│ ───────────}} \\
\color{#D2691E}{\text{       ──────│}}\kern{14pt}\color{#ADD8E6}{\text{[░░░░░▓▓▓▓▓▓▓▓]}}\kern{14pt}\color{#D2691E}{\text{│──────}} \\
\color{#D2691E}{\text{         └─────────┘ ឵឵  ឵឵  ឵឵}}\kern{125pt}\color{#D2691E}{\text{ ឵឵ ឵឵  ឵឵└─────────┘}}\text{}
\end{matrix}
$$

</p>
<p align="center">
<a href="https://github.com/DEAD1nsane"><img title="Github" src="https://img.shields.io/badge/Github-DEAD1nsane-ed2043?style=for-the-badge&logo=github"></a>
</p>
<p align="center">
<a href="https://github.com/DEAD1nsane/Termux-Junk-Cleaner-2.0"><img title="Tool" src="https://img.shields.io/badge/Tool-Termux Junk Cleaner-green.svg"></a>
<a href="https://github.com/DEAD1nsane/Termux-Junk-Cleaner-2.0"><img title="Version" src="https://img.shields.io/badge/Version-3.0.0-yellow.svg"></a>
<a href="https://github.com/DEAD1nsane/Termux-Junk-Cleaner-2.0"><img title="Maintainence" src="https://img.shields.io/badge/Maintained%3F-yes-blue.svg"></a>
<a href="https://github.com/ArjunCodesmith"><img title="Original Author" src="https://img.shields.io/badge/Original-ArjunCodesmith-555555.svg"></a>
</p>

## About

Termux Junk Cleaner is a Termux-only cleanup tool for reclaiming disk space from caches, package-manager stores, logs, temp files, crash dumps and other disposable data. Version 3.0 is a full overhaul: 34 categories, a preview pane in the interactive menu, machine-readable output, age filters and a path-safety model that refuses to touch anything outside the Termux roots.

## Install

```bash
# Clone the repository
git clone https://github.com/DEAD1nsane/Termux-Junk-Cleaner-2.0.git

# Navigate to directory
cd Termux-Junk-Cleaner-2.0

# Install fzf (required for the interactive menu)
pkg install fzf -y

# Make script executable
chmod +x tjc.sh
```

Then run:

```bash
./tjc.sh
```

## Options

| Option | Description |
|--------|-------------|
| `(no args)` | Interactive fzf menu with sizes and a preview pane |
| `--all` | Run every cleanup (asks for confirmation unless `--yes`) |
| `--only k1,k2` | Run only these category keys |
| `--exclude k1,k2` | Skip categories when using `--all` |
| `--dry-run` | Show reclaimable size per category, delete nothing |
| `--info` | Disk analyzer: biggest directories and filesystem usage |
| `--history` | Replay recent cleanup summaries |
| `--list` | List every category key, group and label |
| `--older-than N` | Only delete files older than N days (logs, temp, backups) |
| `--json` | Machine-readable dry-run and summary output |
| `--no-color` | Disable ANSI colors |
| `--quiet` | Skip the loader animation |
| `--yes` | Skip the confirmation prompt |
| `--force` | Bypass the Termux safety check |
| `--help` | Show help |
| `--version` | Print version |

Legacy per-category flags: `-c` cache, `-p` cached packages, `-n` autoremove, `-t` temp, `-b` backups, `-l` logs.

<p align="center">
  <a href="screenshots/dry-run.png">
    <img src="screenshots/dry-run.png" width="80%" />
  </a>
</p>

## What it cleans

| Group | Key | Description |
|-------|-----|-------------|
| system | `backup` | Removes `*.bak` files |
| system | `cache` | Clears `~/.cache` and `$PREFIX/var/cache` files |
| system | `aptcache` | Runs `apt-get clean` + `autoclean` |
| system | `logs` | Removes scoped `*.log` files (cache, tmp, top-level only) |
| system | `temp` | Clears `~/tmp` |
| system | `unused` | Runs `apt autoremove` (simulated first) |
| system | `termuxapp` | Clears the Termux app cache (`/data/data/com.termux/cache`) |
| python | `pycache` | Removes `__pycache__` directories |
| python | `pip` | Runs `pip cache purge` + `uv cache clean` |
| python | `poetry` | Clears `~/.cache/pypoetry` |
| node | `npm` | Clears npm `_cacache` + `_npx` |
| node | `bun` | Clears `~/.bun/install/cache` |
| node | `pnpm` | Runs `pnpm store prune` / clears the store |
| node | `yarn` | Clears Yarn classic, Berry and legacy caches |
| node | `node-gyp` | Clears `~/.cache/node-gyp` |
| node | `node-compile` | Clears Node's compile cache |
| rust/go | `cargo` | Clears registry src + `.crate` files (index kept) |
| rust/go | `cargo-git` | Clears cargo git db + checkouts |
| rust/go | `rustup` | Clears rustup downloads + tmp (toolchains kept) |
| rust/go | `go` | Runs `go clean -cache -testcache` + mod cache |
| jvm | `gradle` | Clears `~/.gradle/caches` + daemon |
| jvm | `maven` | Clears `~/.m2/repository` |
| browser | `playwright` | Clears `~/.cache/ms-playwright` |
| browser | `puppeteer` | Clears `~/.cache/puppeteer` |
| browser | `cypress` | Clears `~/.cache/Cypress` |
| browser | `electron` | Clears `~/.cache/electron` |
| other | `deno` | Clears `~/.cache/deno` |
| other | `composer` | Clears `~/.cache/composer` |
| other | `nuget` | Clears `~/.nuget/packages` + NuGet v3 cache |
| other | `conda` | Clears Miniconda/Anaconda/Miniforge `pkgs` |
| other | `huggingface` | Clears `~/.cache/huggingface` (models re-download) |
| files | `cores` | Removes crash dumps (`core`, `core.*`, `*.core`) |
| files | `brokenlinks` | Removes dangling symlinks |
| files | `emptydirs` | Removes empty dirs (depth >= 3, pruned trees skipped) |

### Re-download and rebuild costs

- `huggingface`, `playwright`, `puppeteer`, `cypress` and `electron` delete large downloads that must be fetched again.
- `maven` also holds artifacts installed locally with `mvn install`; those only come back when you build the project again.
- `pnpm` is pruned with `pnpm store prune`, never deleted by hand, because projects hard-link into the store.
- `cargo` keeps the registry index and `rustup` keeps installed toolchains.

## Features

- **Interactive Menu** with fzf checkbox selection, size annotations and a preview pane (`ctrl-p`)
- **Selective Cleanup** across 34 categories
- **Visual Feedback** with animated loading bars
- **Confirmation Preview** with estimated reclaimable size
- **Cleanup Summary** with files, dirs, links, packages, space and time
- **Disk Analyzer** (`--info`) for the biggest directories and filesystem usage
- **History** (`--history`) with JSONL records in `~/.cleanup_history.jsonl`
- **Machine-readable output** (`--json`) for scripts
- **Age filter** (`--older-than N`) for logs, temp and backups
- **Safety gate** that refuses to run outside Termux unless `--force` is passed
- **Path guard** that refuses deletion outside `$HOME`, `$PREFIX` and the Termux app cache

## Controls

| Key | Action |
|-----|--------|
| `Up` / `Down` | Navigate |
| `Tab` | Select / Deselect |
| `Ctrl+A` | Select all |
| `Ctrl+D` | Deselect all |
| `Ctrl+P` | Toggle preview |
| `Enter` | Start cleanup |
| `Esc` | Quit |

## Screenshots

<p align="center">
  <a href="screenshots/unselected.png">
    <img src="screenshots/unselected.png" width="30%" />
  </a>
  <a href="screenshots/selected.png">
    <img src="screenshots/selected.png" width="30%" />
  </a>
  <a href="screenshots/finished.png">
    <img src="screenshots/finished.png" width="30%" />
  </a>
</p>

## Credits

**ArjunCodesmith** - Original author and creator, logo design

**DEAD1nsane** - Maintainer, interactive menu UI, loading animations and v3.0 overhaul

**Cluster fork additions** - dev-tool caches, `__pycache__`/core-dump/dangling-link/empty-dir cleaners, size-preview confirmation, `--info` / `--history` / `--only` / `--exclude`, Termux safety gate