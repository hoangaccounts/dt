# Changelog

## v0.1.0

- Initial public MVP release.
- Self-documenting CLI (`dt list`, `dt tags`, `dt help <tool>`).
- Included tools:
  - `ai-context` (scan/update shareable AI context)
  - `zip-project` (share-friendly project zips)
  - `git-aliases`, `jump-dir`, `prompt`
- Bats test suite under `test/`.

## 2026-11-29 — App language

- Added `dt al` with project defaults, device selection, iOS launch overrides, Android per-app locale/reset, and mocked tests. Real-device validation is pending.

- Added interactive `dt al config` with detected app IDs, numbered device selection and saved defaults; retained `configure` alias and added wizard tests.

- Changed the config wizard to choose a physical device first (simulators/emulators follow), then select an installed app by name and ID; project matches and saved defaults stay prioritized.

- Added `dt al install`, `uninstall`, and `status` for direct `al` usage in Bash/Zsh; configuration survives uninstall. Added shell lifecycle tests.

- Added `al switch` to select a language by number from an alphabetical menu of names and codes, retaining direct language-code commands.

- Replaced generic argparse usage with explicit `al <language>`, `al switch`, `al config`, platform overrides and examples in help; added regression coverage.

- Made the last configured app/device globally active; first-use `al switch` opens setup and continues to language selection. Retained explicit project profiles and compatibility with unambiguous legacy configurations.

- Corrected Android switch regression test to provide a complete explicit target after introducing first-use setup; added separate Android first-use setup coverage.

- Extended `al status` with the saved active platform, app ID and device ID, or a not-configured message; `--project` displays the local profile. Added status regression tests.

- Added app-specific locale discovery to switch/list, with matching local iOS builds/source, installed simulator metadata, Android localeConfig/source and labeled fallback.

- Corrected malformed fallback-count assertion and removed accidentally duplicated Bats tests; preserved app-specific discovery coverage.

- Show device name and last successfully selected language in `al status`. Track each app/device independently, preserve selections on dry-run/failure, and label iOS overrides as temporary.

- Include device type next to the device name in `al status`, with cached metadata and an explicit unknown fallback for unavailable legacy devices.

- Avoid repeated full device discovery for configured language launches and status; add explicit `al status --refresh` and reuse the device selected during setup. Preserve failure handling and per-target language state.

- Replace `al` with `alang` and `aloc`, sharing cached configuration and independent iOS regional/language overrides. Install migrates the dt-owned shell block; Android region-only changes are rejected.

## 2026-11-29 — Tool discovery

- Simplified `dt list` and tag-filtered lists to aligned command and alias columns. Preserved diagnostics and detailed tool help.

## 2026-12-04 — Device Helper

- Added `dh` facade for dark mode, TalkBack, app language and locale, with scoped target switching, saved status, reversible shell shortcut and regression tests. Existing tools and selections remain unchanged.

## 2026-12-04 — Font size and show taps

- Added fs and st with dh routing, verified Android current-user settings, nearest iOS Dynamic Type size and legacy Simulator host tap preferences. Shared device discovery and added mocked regression tests.

## 2026-12-04 — Bulk shortcut management

- Added dt install all / uninstall all with confirmation, dry run, opt-in shortcut discovery, preserved settings and failure reporting.

## 2026-12-04 — Tap styles

- Added st styles with interactive selection, direct style names/numbers, per-device persistence, native Android crosshair/combined indicators and legacy iOS circle. Custom overlays are not included.

- Removed the redundant crosshair-only selection; option 2 now enables circle + crosshair, and previously saved crosshair-only selections resolve to the combined style.

## 2026-12-12 — Clipboard capture

- Added `dt copy` for streaming terminal output, saving the last capture in private temporary storage and copying to macOS clipboard. Interactive no-argument invocation and explicit `--last` replay the saved log. Added discovery, documentation and regression tests.

- Corrected clipboard replay: both interactive `dt copy` and `dt copy --last` now print the saved capture before copying it again.

- Separated capture and replay into `dt copy` and `dt paste`. Bare interactive `dt copy` shows help. `dt paste` supersedes `dt copy --last` and preserves existing saved captures. Added generic opt-in no-argument execution metadata.

- Scoped capture logs by physical Git worktree or current directory, with independent named slots. Added `dt clipboard` for listing and preview without system clipboard changes and explicit per-slot/project cleanup. Old unscoped logs remain untouched; repaired malformed clipboard regression tests.

- Added `c`, `v` and `cb` shortcuts for copy, paste and clipboard respectively; retained full commands and existing project/slot behavior.

- Added cross-project clipboard catalog (`dt cb --all`), interactive terminal selection (`--browse`) and a native macOS SwiftUI browser (`--gui`) with search, bounded previews and full-output Copy. Record project labels without relocating existing captures; show older unlabeled and legacy logs.

- Changed the clipboard GUI launcher to compile a native executable using swiftc, bypassing the Swift interpreter's JIT symbol-resolution failures. Cache builds by source and toolchain in private temporary storage.

- Fixed GUI launcher source resolution from any working directory, corrected cache-key parameter expansion, captured Swift version stderr, and added mocked compilation/cache regression tests.

- Improved the clipboard GUI with project sections, capture counts, slot-first rows, compact copy icons and a larger preview. Replaced string-based path authorization with owner-checked directory-relative opens; clear stale preview errors when selection changes.

- Fixed terminal clipboard browser EXIT-trap cleanup after selection; keep temporary snapshots in a dedicated subshell and test success/failure cleanup. Display legacy slot as default.

- Clarified clipboard browser visual hierarchy: 20-point bold project headers, indented 14-point slot rows, clear section spacing and a restrained selection highlight instead of the gray native sidebar. No capture or storage behavior changed.

- Keep terminal clipboard browsing active after copy or invalid input, refresh the menu between selections, and exit on q, Enter or EOF. Accept --browser as an alias for --browse; add repeated-selection regression tests.

- Added confirmed per-capture deletion in the native clipboard browser. Validate owner, file type and captured file identity before deleting; refresh the catalog without touching the macOS clipboard.

- Format terminal clipboard catalogs as aligned columns, with local modification timestamps, byte sizes and bounded sanitized previews. Preserve full output on copy and fit narrower terminals where practical.

- Match the clipboard preview title to the sidebar project heading typography (20-point bold).

- Expand clipboard catalog previews to the actual available terminal width, measuring tty dimensions before falling back to tput. Retain the bounded preview for redirected output.

- Limit `dt c` and `dt v` console output to five lines or 400 characters, report hidden and total logical line counts and confirm successful full clipboard copy. Preserve original saved bytes and explicit full inspection with `dt cb <slot>`.

- Show aligned SLOT, LINES and BYTES columns in the current-project clipboard listing, counting unterminated final lines consistently with capture previews.

- Show only the last nonblank line (up to 200 characters) for copy and paste, with one combined clipboard status, slot, total/hidden counts and clipping indicator. Repair duplicated clipboard regression test blocks.

- Separate interactive capture and replay output from the shell command with a blank line, labeled divider, and green success/red failure status. Honor `NO_COLOR` and dumb terminals; keep redirected output unchanged.

- Refine copy/paste previews with three tail lines and Captured/Retrieved headers; put clipboard result in the closing divider.

- Add project clipboard listing previews and adapt terminal capture/replay preview width to the live terminal with a four-column margin.

- Simplify interactive copy/replay display to plain dividers around the preview and a single clipboard status footer with slot and shown/total counts.

- Clarify the interactive footer with separate preview and complete clipboard line counts and slot name; retain width-aware fallbacks.

- Lead interactive clipboard footer with the colored copy result, then slot and concise showing-last count.
