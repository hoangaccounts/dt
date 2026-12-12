# dt

I built a little CLI toolbox I use every day — it helps me stay oriented, cut friction, and keep repos consistent. It also adds some guardrails for AI-assisted coding.

- **Discover tools:** `dt list` (command and alias columns), `dt tags`; use `dt help <command>` for descriptions and versions.
- **Read help:** `dt help <tool>` or `dt <tool>` (except argument-free execution tools such as `dt paste`)
- **Run tools:** `dt <tool> [args...]`

## Demo

[![dt demo](https://asciinema.org/a/6kRz225VApQqnuLh.svg)](https://asciinema.org/a/6kRz225VApQqnuLh)

## Install / Uninstall

See [`INSTALL`](docs/install/).

Install or uninstall all supported standalone shortcuts together (including the dt launcher):

```bash
./dt install all --yes
dt uninstall all --yes
# Preview either operation with --dry-run.
```

Bulk operations discover opt-in tool headers, reuse each tool's installer and preserve saved configurations. Includes dh, dm, tb, fs, st, alang, aloc, jd and jump-dir; excludes prompt customization, Git aliases and project/repository setup. Open a new terminal after either operation. If any shortcut fails, successful changes remain and the launcher is retained; resolve the error and retry. The existing PATH entry is preserved on uninstall.

Change History: 2026-12-04 — Added bulk shortcut installation and removal.

## Design goals

- **No registry:** tools are discovered by scanning `tools/`.
- **Docs live with code:** each tool has a man-style header at the top (DRY).
- **Safe by default:** `dt <tool>` prints help unless a tool explicitly opts into argument-free execution; tools use confirmations for persistent changes.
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

- **`copy`** — display, save and copy command output.
- **`paste`** — display and recopy a saved project-scoped slot.
- **`clipboard`** — inspect and clear DT's saved captures.

- **`fs`** — change system font scale.
- **`st`** — show or hide tap indicators.

- **`dh`** — Device Helper, a unified facade for mobile testing tools.

- **`dm`** — control system dark mode on Android and iOS simulators.
- **`tb`** — turn Android TalkBack on or off on a remembered ADB device.
- **`alang` / `aloc`** — switch app languages or iOS regional locales independently.
- **`ai-context`** — generate structured AI assistant context from your standards, workflows, and projects.
- **`docs`** — install the standard project docs pack into a target directory.
- **`git-aliases`** — print and optionally install a safe git alias set.
- **`jump-dir`** — bookmark and jump to frequently used directories.
- **`tab-title` (`tt`)** — automatically label macOS Terminal tabs by Git project.
- **`prompt`** — install a reversible, git-aware shell prompt.
- **`repo-baseline`** — install PR workflow baseline (branch protection, CI, traceability). See [repo-baseline docs](docs/repo-baseline/).
- **`zip-project`** — create a share-friendly zip of a project (excludes common caches).

---

## Tool details

### copy / paste / clipboard

Shortcuts: `dt c` = `dt copy`, `dt v` = `dt paste`, `dt cb` = `dt clipboard`. All arguments work identically.

```bash
some-command 2>&1 | dt copy       # default slot for the current project
some-command 2>&1 | dt copy build # separate named slot
dt paste                          # preview and copy default slot
dt paste build                    # preview and copy build slot
dt clipboard                      # interactive current-project picker (newest first)
dt cb --list                      # list saved slots, line and byte counts
dt clipboard build                # inspect without changing system clipboard
dt clipboard --clear build        # remove only build
dt clipboard --clear              # remove default
dt clipboard --clear --all        # clear this project only
dt cb --all                       # list captures across projects
dt cb --browse                    # select and copy from a terminal menu
dt cb --gui                       # native macOS browser with preview and Copy buttons
dt help clipboard                 # help
```

Scopes use the physical Git worktree root (shared by its subdirectories); outside Git they use the physical working directory. Independent checkouts and worktrees are isolated. The default slot is named `default`; named slots do not overwrite it. Repeating a capture in the same scope and slot replaces that slot atomically. Both copy and paste display only the last nonblank line (up to 200 characters), followed by a single status line with the clipboard result, project/slot, total and hidden line counts, and any preview clipping. The full original bytes are saved and copied; use `dt cb [slot]` (specify `default` for the default capture) to inspect the complete saved output. The macOS clipboard itself is global; any successful copy or paste can change it. DT clipboard inspection and cleanup never change it. In a terminal, bare `dt cb` opens a numbered current-project picker with a one-line preview and a marker on the newest saved capture matching the actual clipboard. Select with arrows or type a number, then Enter to copy and exit; Esc or q cancels. Redirected `dt cb` and `dt cb --list` remain read-only.

Private logs reside under `${TMPDIR:-/tmp}/dt-copy-${UID}/projects/<scope-hash>/<slot>.log`. The old unscoped dt-copy.log is left untouched because its originating project is unknown; it is not automatically imported. Temporary storage can be purged by the OS. Requires macOS pbcopy for copy/paste, Bash 3.2+, and shasum or sha256sum. No extra installation. Avoid capturing secrets. Use `2>&1` to include stderr. Interactive bare `dt copy` shows help; explicit `dt help paste` does not replay.

Change History: 2026-12-12 — Added clipboard capture and replay with private temporary storage.
2026-12-12 — Display saved output on replay, as well as copying it.
2026-12-12 — Separate capture and replay into copy and paste.
2026-12-12 — Scope captures by project, add named slots and DT clipboard inspection and cleanup.
2026-12-12 — Add c, v and cb aliases using existing DT alias discovery.
2026-12-12 — Add cross-project listing, interactive terminal selection and native clipboard browser.

The GUI uses the installed macOS Swift toolchain, runs in the launching terminal until its window closes, and needs no server or extra installation. Filter by project or slot; select a capture to preview up to 128 KiB; Copy always copies the full saved output. Refresh reloads the catalogue. Existing hashed project folders are preserved: DT records the project path when next visited; until then the browser shows an unknown-project label with its hash prefix. The old unscoped log also appears in the global catalogue. Terminal inspection (`--all`) does not change the system clipboard; explicit Copy or terminal `--browse` selection does.

### dh

Install the optional direct command:

```bash
dt dh install --yes
# Source the printed shell rc file or open a new terminal.
dh help
dh dm on
dh tb off
dh lang fr
dh locale en_GB
dh status
dh switch dm
```

The facade delegates to the existing tools, preserving their configuration and exit codes. `dh status` shows saved target configuration; use `dh dm status` or `dh tb status` for live configured modes. `dh switch` prompts for a target scope; `dh switch lang` or `dh switch locale` opens app/device configuration, while `dh lang switch` chooses a language. The underlying targets remain independent, except language and locale already share app configuration. Existing direct commands remain available. Remove just the facade shortcut with `dh uninstall --yes`.

Change History: 2026-12-04 — Added Device Helper facade; retained independent target state and existing commands.

---

### fs / st

```bash
dh fs 1.0      # default font size
dh fs 2.0      # 200% requested scale
dh fs status
dh st on
dh st off
dh st status
dh st styles      # select native style interactively
dh st styles both
dh switch fs
dh switch st
```

Both tools remember their own device targets. They also work as `dt fs` and `dt st`; install optional direct shortcuts with `dt fs install --yes` and `dt st install --yes`. Android writes and verifies the current user's system settings. Android 14+ scales text nonlinearly; 2.0 is the configured scale, not a guarantee that every glyph doubles. iOS simulator font size selects the nearest Dynamic Type category using the 17-point Body reference; 2.0 maps to accessibility-large (33 points). iOS tap indicators use the legacy Simulator.app host preference, affect all simulator windows, may need an app restart and are not supported for Device Hub or physical iOS devices. Device-only recordings may omit the overlay.

Android offers small circle and combined circle + crosshair (including traces and coordinates). Selecting a style enables it immediately; the last selected style is remembered per Android device and restored by `st on`. `st off` turns off both indicators. iOS legacy Simulator offers only the circle. Custom large circles, rings and ripples require a separate overlay and are not implemented.

Change History: 2026-12-04 — Added font scale and show taps tools with facade routes and shared discovery.
2026-12-04 — Added interactive native tap styles and per-device persistence.
2026-12-04 — Removed redundant crosshair-only option; existing saved selections use combined style.

---

### tb

Install the optional direct Bash/Zsh command:

```bash
dt tb install --yes
# Open a new terminal or source the printed rc file.
tb on
tb off
tb uninstall --yes
```

```bash
dt tb on
dt tb off
dt tb status
dt tb switch          # choose a different device
dt tb switch SERIAL   # select a specific connected device
```

Requires Python 3 and an authorized Android device or emulator via ADB. The first use selects the only available device or asks you to choose; the serial is stored in `~/.dt/tb/device`. The tool discovers Google or Samsung TalkBack, targets the current Android user, and preserves other accessibility services. Explicit on/off commands apply immediately; `dt tb` prints help. Status verifies the configured service, not audible speech.

Change History: 2026-12-01 — Added TalkBack controls, persistent device selection and switching.
2026-12-01 — Added optional direct tb shortcut with reversible installation.
2026-12-01 — Renamed device command to switch; existing saved selection preserved.

---

### dm

```bash
dt dm install --yes
# Open a new terminal or source the printed rc file.
dm on
dm off
dm status
dm switch
dm switch ID
dm uninstall --yes
```

Works with authorized Android devices/emulators via ADB and booted iOS simulators via Xcode. Saves the selected target independently of tb in `~/.dt/dm/device`. On/off forces dark/light appearance (replaces Android automatic scheduling); status reports configured mode, including automatic/custom modes rather than claiming actual rendering. Physical iOS devices are not supported.

Change History: 2026-12-01 — Added dark mode control and shared device-control helpers.

---

### alang / aloc

Install both optional Bash/Zsh shortcuts:

```bash
dt alang install --yes
# Open a new terminal to remove the old al function from the session.
alang config
alang fr
aloc en_GB
alang status
```

Both commands share the active app/device configuration in `~/.dt/app-language/active.json`, project profiles (`--project`), and cached device metadata. Either can configure, display status, install or uninstall both shortcuts. Installation replaces only the old dt-owned shell block; there is no `al` command.

`alang switch` and `alang list` use app-specific language discovery when available; fallback codes are labeled. Use `--source` to specify a matching project or iOS app bundle. Android language changes require API 33+ and confirmation or `--yes`; they persist until reset.

`aloc` is an independent iOS regional override: use a direct language-region identifier (e.g. `fr_CA` or `en-GB`), `aloc list`, or `aloc switch` for common locales. Both commands relaunch the exact target with the other saved override intact. `alang reset` removes only AppleLanguages; `aloc reset` removes only AppleLocale. Status shows last successful overrides, not live device settings. `--dry-run` does not write settings; `status --refresh` refreshes device metadata. Android has no equivalent independent app-region override; `aloc` refuses it. No global settings or app data are changed. For first-launch currency tests, reset the app's data separately.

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
2026-11-29 — Replace `al` with `alang` and `aloc`; share configuration and independent iOS launch overrides.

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

Install the existing shell integration (rerun to upgrade): `dt jd install --yes`. After opening a new terminal or sourcing the printed rc file, use `jd add-here work`, `jd work`, `jd list`, `jd rm work`, and `jd uninstall --yes` directly. Use `jd -- list` to jump to a shortcut named `list` rather than list shortcuts. Uninstall preserves saved mappings.

Change History: 2026-12-01 — Direct jd management commands without dt prefix.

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

### tab-title (tt)

```bash
dt tt install --yes
# Open a new Terminal tab, or source your .zshrc.
dt tt color                 # interactive picker inside a Git repository
dt tt color green           # direct assignment, even if already used
dt tt list                  # all colors and assigned projects
dt tt set 'GoodStocks'      # rename without changing color
dt tt status
dt tt reset
dt tt uninstall --yes
```

Works with local interactive Zsh sessions in Apple Terminal; uses OSC 1 to change the tab title only. Each Git worktree root receives the first unused nonwhite circle emoji and its directory name. Eight distinct colors are assigned before white becomes the fallback for all additional repositories. Use `dt tt color` to select any of the nine colors, including colors already in use; `dt tt list` shows all assignments. Use `dt tt set` to rename independently. `dt tt reset` restores the repository name and first available automatic color, excluding its own current assignment. The master registry is `~/.dt/tab-title/colors.tsv` (tab-separated key, color, title, project path); do not edit it while a writer is active. Other directories use their own names. Configuration is local under `~/.dt/tab-title/`, preserved on uninstall. No Homebrew, background services, administrator permissions or changes to the existing prompt. If Terminal adds extra information to the title, open Terminal > Settings > Profiles > Tab and uncheck “Show other items when there is a custom title.” Install separately from `dt install all`, like the prompt integration. Restart existing sessions after uninstall.

Change History: 2026-12-12 — Added automatic Git-project tab titles, local overrides and reversible Zsh setup.
2026-12-12 — Centralized assignments, added color picker/list, and reserved white for overflow after eight nonwhite colors.
2026-12-12 — Color, rename and reset commands update the current Apple Terminal tab directly and refresh an existing installed resolver, without sourcing the shell configuration.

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
- Optional `SHORTCUTS` lists direct commands installed by this tool; only include it if install/uninstall both accept `--yes` and safely preserve user data. Shared installers opt in once.
- `### END HELP`

Keep tags strict and lowercase. Run `./dt tags` to see the approved list.

---

## License

MIT — see `LICENSE`.

<!-- Change History: 2026-11-29 — Document compact dt list and detailed help; preserve merged language/locale documentation. -->

2026-12-12 — Compile the native clipboard GUI with swiftc and cache the executable privately by source, SDK, architecture and compiler version. Avoid Swift interpreter/JIT symbol-resolution failures.

2026-12-12 — Fixed the GUI source path and cache key; launch works independently of the caller's working directory, with compiler version diagnostics captured in the cache signature.

2026-12-12 — Group GUI captures by project, emphasize slot names, widen the preview, and use validated directory-relative file access to avoid macOS temporary-path spelling mismatches. Existing captures and permissions are preserved.

2026-12-12 — The terminal clipboard browser refreshes and repeats its menu after each selection; press q or Enter to quit. `--browser` is accepted as an alias for `--browse`.

2026-12-12 — GUI Delete removes one selected saved capture after confirmation, including legacy captures. The browser refreshes after deletion; the system clipboard is not changed. If the capture changed since loading the catalog, deletion is refused until refreshed.

2026-12-12 — Cross-project terminal catalogs display aligned project, slot, local last-modified timestamp, byte count and up to 40 characters of single-line preview (shorter in narrow terminals). Preview sanitization affects display only; selecting a capture still copies the full saved output.

2026-12-12 — Terminal clipboard previews fill remaining live terminal columns, including widths beyond 40 characters. Non-terminal output retains a 40-character preview; the full saved capture is unchanged.

2026-12-12 — Limit copy and paste console output to a compact preview with line counts and clipboard confirmation, without truncating saved captures or clipboard contents.

2026-12-12 — Current-project clipboard listing now shows aligned line and byte counts; an unterminated last line counts as a line.

2026-12-12 — Reduce copy and paste console output to a last-line preview and one combined status line.

2026-12-12 — Interactive copy and paste output includes a labeled divider and green/red clipboard status; redirected output remains plain. Set `NO_COLOR=1` to disable terminal colors.

2026-12-12 — Interactive previews show the last three nonblank lines, a Captured/Retrieved header with total lines, omitted-line count, colored clipboard status in the bottom divider, and project/slot below. Each preview line is capped at 200 characters. Redirected output has no terminal decoration.

2026-12-12 — Current-project listing includes the last nonblank line as PREVIEW. Interactive capture/replay preview lines and project listings fit the measured terminal width with a four-column right margin. Preview text is sanitized to printable ASCII to avoid wide/control characters affecting layout; full saved and clipboard bytes remain unchanged.

2026-12-12 — Interactive copy and replay now show three tail lines between plain dividers, followed by a single colored clipboard footer (slot and last N of total lines). No redundant header, hidden-line row, or project path.

2026-12-12 — Interactive footer distinguishes the preview from the full clipboard copy: `Preview: last 3 lines · ✓ Copied all 31 lines to clipboard · build`. Narrow terminals use shorter wording.

2026-12-12 — Interactive footer now leads with clipboard success: `✓ Copied 31 lines to clipboard · build · Showing last 3`. Narrow terminals omit lower-priority metadata as needed.

2026-12-12 — Bare interactive `dt cb` now selects current-project captures newest first, previews their last nonblank line, marks live clipboard matches and exits after a successful copy. `--list`, cross-project browsing and GUI remain available.

### Clipboard command recording (Zsh)

Run `dt cb install --yes` once, then open a new Terminal tab or source your Zsh configuration. Capture as usual: `git status 2>&1 | dt c status`. The full typed command is stored locally as a macOS extended attribute on the capture file. The picker shows the total output line count beside each slot, one truncated command line and up to three last nonblank output lines. `dt cb --command status` prints the full stored command. Older captures have no command until replaced. `dt cb uninstall --yes` disables recording without deleting existing captures. Commands and output may contain secrets; avoid capturing sensitive data. No Homebrew required.

Change History: 2026-12-12 — Add reversible Zsh command capture, full-command inspection and three-line output previews; keep command display to one line.

2026-12-12 — Show total output line count in each interactive clipboard entry, including blank lines and a final unterminated line.

2026-12-12 — Label clipboard picker previews `Command:` and `Output:`; use cyan for the command and muted gray for the output label when color is enabled. Keep previews width-bounded and adjust paging for the extra label row.

2026-12-12 — `dt cb` displays compact current-project rows (#, Slot, Lines, Command, Output); `dt cb --browse` adds a Project column colored from `dt tt`'s existing registry. Right opens full scrollable command, capture timestamp, project, slot and output; Left returns without copying. Enter copies and exits. The current-project header uses its assigned tab-title color. `--list`, `--all` and GUI remain available.

2026-12-12 — In clipboard detail previews, Up/Down scroll by one screenful (like b/Space); in the list they still select adjacent captures.

2026-12-12 — Preview footer shows current/total page numbers alongside the rendered-row range; counts reflect the preview viewport and wrapped content, including the header.
