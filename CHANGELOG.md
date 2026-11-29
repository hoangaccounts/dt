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
