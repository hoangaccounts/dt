# dt

I built a little CLI toolbox I use every day — it helps me stay oriented, cut friction, and keep repos consistent. It also adds some guardrails for AI-assisted coding.

- **Discover tools:** `dt list`, `dt tags`
- **Read help:** `dt help <tool>` or `dt <tool>`
- **Run tools:** `dt <tool> [args...]`

## Demo

[![dt demo](https://asciinema.org/a/6kRz225VApQqnuLh.svg)](https://asciinema.org/a/6kRz225VApQqnuLh)

## Install / Uninstall

See [`INSTALL`](docs/install/).

## Design goals

- **No registry:** tools are discovered by scanning `tools/`.
- **Docs live with code:** each tool has a man-style header at the top (DRY).
- **Safe by default:** `dt <tool>` prints help; tools use confirmations for persistent changes.
- **Portable:** no background services, no daemons, no lock-in.

## Quickstart (run from repo)

```bash
git clone https://github.com/hoangaccounts/dt
cd dt

./dt list
./dt tags
./dt help zip-project
./dt zip-project run .
```

If you downloaded a ZIP (not a git clone) and `./dt` says `permission denied`, run:

```bash
chmod +x dt bootstrap tools/*
```

## Included tools

- **`app-language` (`al`)** — switch installed iOS or Android app languages.
- **`ai-context`** — generate structured AI assistant context from your standards, workflows, and projects.
- **`docs`** — install the standard project docs pack into a target directory.
- **`git-aliases`** — print and optionally install a safe git alias set.
- **`jump-dir`** — bookmark and jump to frequently used directories.
- **`prompt`** — install a reversible, git-aware shell prompt.
- **`repo-baseline`** — install PR workflow baseline (branch protection, CI, traceability). See [repo-baseline docs](docs/repo-baseline/).
- **`zip-project`** — create a share-friendly zip of a project (excludes common caches).

---

## Tool details

### app-language

Install the optional direct shell shortcut once, just like `jd`:

```bash
dt al install
# Open a new terminal (or source your shell rc).
al config
al switch # select a numbered language
al de
al list
```

`dt al status` reports the shortcut and saved active platform, app ID, device name (ID fallback) and type (physical, simulator, or emulator), and last successfully selected language (even when disconnected if previously recorded); `dt al status --project` displays the local profile; status uses cached metadata without device scans (`al status --refresh` refreshes the name/type). Configured language switches target the cached device directly and report launch errors rather than selecting a different device; `dt al uninstall` removes only the dt-owned shell block and keeps app/device preferences. Existing `al` aliases/functions are not replaced. Bash and Zsh are supported. All commands also work with the `dt al` prefix.

From any directory, configure the active app and device once:

```bash
dt al config # choose platform, app and device interactively
dt al devices
dt al switch
dt al de
dt al en
dt al list
dt al android fr --app com.example.app --yes
dt al android reset --yes
```

The config wizard lists physical devices first, then simulators/emulators. After device selection it lists app names and installed IDs (Android package IDs), prioritizing project matches and saved choices. Manual entry is a fallback. For automation, use `dt al config ios --app com.example.app --device YOUR_UDID --yes`. The last configured target is active globally, stored in `~/.dt/app-language/active.json`. Run `al switch` from any directory; if no complete target exists, it opens setup and then the language menu. Configuring inside a recognized app project also saves a project profile; `--project` explicitly uses that profile. A single unambiguous older configuration is reused automatically. Explicit platform and device overrides remain available. `al switch` and `al list` discover languages from installed iOS simulator bundles, matching iOS source catalogs or local Xcode builds, Android device localeConfig overrides when available, or matching Android manifest localeConfig/resource qualifiers. The source is labeled; local metadata can differ from the installed version. A matching source project is remembered during configuration; use `al config --source /path/to/project` (or a matching iOS `.app`) explicitly when needed. If unavailable, the 21 common codes are labeled unverified fallback. Direct language tags remain accepted. iOS uses temporary launch arguments. Android requires API 33+ and persists the per-app locale until reset. Android changes and configuration writes require confirmation or `--yes`. Use `--dry-run` to inspect commands without changing app settings (device discovery still runs). No global device locale is changed.

Change History: 2026-11-29 — Added language testing tool.
2026-11-29 — Added interactive `config` wizard; retained `configure` as a compatibility alias.
2026-11-29 — Physical devices first; select installed apps from a numbered list.
2026-11-29 — Added reversible direct `al` shell shortcut.
2026-11-29 — Added `al switch` for numbered language selection, ordered alphabetically by language name.
2026-11-29 — Clarified `al help` and `al --help` with command syntax and examples.
2026-11-29 — Global active target and automatic first-use setup; local profiles retained.
2026-11-29 — Status displays saved active configuration without querying devices.
2026-11-29 — Discover app-specific languages and label the metadata source.
2026-11-29 — Status shows cached device names and last successful language per app/device; iOS override is temporary.
2026-11-29 — Status also identifies physical devices, simulators, and emulators.
2026-11-29 — Cached switches and status skip full device discovery; `al status --refresh` explicitly refreshes metadata.

---

### ai-context

Generate rich context files for AI assistants (Claude, GPT, etc.) that include your coding standards,
workflow preferences, personal expertise, and project-specific details.

```bash
# Create context for a new project
dt ai-context new --name my-app --type android --size medium

# Scan an existing project
dt ai-context scan .

# Update with session summary
dt ai-context update my-app ./session-notes.md

# Manage experimental context files
dt ai-context labs status

# Check status
dt ai-context status
```

The tool auto-installs a curated context library on first use at:

```
~/.dt/ai-context/
```

You can customize behavior by editing templates in:

```
~/.dt/ai-context/context-library/personal/
```

**Experimental features**

Add experimental context docs to:

```
~/.dt/ai-context/context-library/labs/
```

These are automatically loaded during context generation and can be promoted later.

---

### docs

Install the standard docs pack into the current project or another destination.

```bash
dt docs init
dt docs init --dry-run
dt docs init --dest ./sandbox --project-name "Sandbox" --yes
```

---

### git-aliases

Print and optionally install a safe git alias set.

```bash
dt git-aliases list
dt git-aliases install
```

---

### jump-dir

Bookmark and jump to frequently used directories.

```bash
# List saved directories
dt jump-dir list

# Add the current directory (or a path) under a name
dt jump-dir add work .
dt jump-dir add gs ~/dev/goodstocks-android

# Jump to a saved directory
dt jump-dir go work
```

Saved directories persist across shells and machines (once dt is installed).

---

### prompt

Install and manage a git-aware shell prompt with optional themes.

```bash
# Install prompt integration (adds a dt-managed block to your shell rc)
dt prompt install

# Switch prompt theme
dt prompt use git
dt prompt use minimal

# List available prompt themes
dt prompt list

# Uninstall prompt integration
dt prompt uninstall
```

The prompt is **dt-owned and reversible**:
- All changes live inside a clearly marked block in your shell rc
- `dt prompt uninstall` removes everything cleanly

---

### zip-project

Create a share-friendly zip of a project (excludes common caches).

```bash
dt zip-project run .
dt zip-project run . --output myproject.zip
```

---

## Testing

Tests are written using **bats-core**.

Install bats:

```bash
# macOS
brew install bats-core

# Ubuntu / Debian
sudo apt-get update && sudo apt-get install -y bats
```

Run the test suite:

```bash
./dt test
```

---

## Contributing (add a tool)

Create an executable file in `tools/` with the required header keys:

- `VERSION`
- `SUMMARY`
- `TAGS`
- `SYNOPSIS`
- `SAFETY`
- `### END HELP`

Keep tags strict and lowercase. Run `./dt tags` to see the approved list.

---

## License

MIT — see `LICENSE`.
