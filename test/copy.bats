#!/usr/bin/env bats
# Change History: 2026-12-12 — Deduplicate malformed test blocks and verify last-line preview and combined status.
# Change History: 2026-12-12 — Verify project listing line and byte counts, including empty and unterminated captures.
# Change History: 2026-12-12 — Verify compact previews, full-byte preservation, hidden line counts and clipboard confirmation.
# Change History: 2026-12-12 — Verify wide terminal previews expand beyond 40 characters and remain within the measured width.
# Change History: 2026-12-12 — Test aligned catalog timestamps, bounded previews and safe control-character rendering.
# Change History: 2026-12-12 — Test repeated menu selection, invalid input, quit and cleanup.
# Change History: 2026-12-12 — Exercise terminal browser copy and cleanup, including clipboard failure.
# Change History: 2026-12-12 — Cross-project catalog and backward compatibility regression coverage.
# Change History: 2026-12-12 — Verify clipboard aliases, including piped capture and argument-free replay.
# Change History: 2026-12-12 — Replace malformed duplicated tests; test project isolation, named slots, inspection and cleanup.
# Change History: 2026-12-12 — Capture/replay, help and clipboard failure tests.
load "support/test_helpers.bash"

setup() {
  export TMPDIR="$BATS_TEST_TMPDIR"
  export MOCK_CLIPBOARD="$TMPDIR/clipboard"
  mkdir -p "$TMPDIR/bin" "$TMPDIR/project-a/sub" "$TMPDIR/project-b" "$TMPDIR/plain-a" "$TMPDIR/plain-b"
  export PATH="$TMPDIR/bin:$PATH"
  cat > "$TMPDIR/bin/pbcopy" <<'EOF'
#!/usr/bin/env bash
if [[ "${MOCK_FAIL:-0}" == 1 ]]; then exit 1; fi
cat > "$MOCK_CLIPBOARD"
EOF
  chmod +x "$TMPDIR/bin/pbcopy"
  export DT_BIN="$(dt_bin)"
  git init -q "$TMPDIR/project-a"
  git init -q "$TMPDIR/project-b"
  cd "$TMPDIR/project-a"
}

capture() { printf '%s' "$1" | "$DT_BIN" copy "${2:-default}"; }

@test "copy saves and copies exact bytes; paste previews and recopies them" {
  printf 'one\ntwo\nno trailing newline' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" copy < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [[ "$output" == *"no trailing newline"* ]]
  [[ "$output" == *"3 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  "$DT_BIN" cb default > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  printf overwritten > "$MOCK_CLIPBOARD"
  run "$DT_BIN" paste
  [ "$status" -eq 0 ]
  [[ "$output" == *"3 total lines"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "Git subdirectories share slots but repositories and named slots are independent" {
  capture first
  capture build-output build
  capture tests-output tests
  cd sub
  run "$DT_BIN" paste build
  [ "$status" -eq 0 ]
  [[ "$output" == "build-output"$'\n'* ]]
  run "$DT_BIN" paste
  [[ "$output" == "first"$'\n'* ]]
  cd "$TMPDIR/project-b"
  capture second
  run "$DT_BIN" paste build
  [ "$status" -ne 0 ]
  cd "$TMPDIR/project-a"
  run "$DT_BIN" paste tests
  [[ "$output" == "tests-output"$'\n'* ]]
  run "$DT_BIN" paste
  [[ "$output" == "first"$'\n'* ]]
}

@test "outside Git use the physical current directory" {
  cd "$TMPDIR/plain-a"
  capture a
  cd "$TMPDIR/plain-b"
  capture b
  cd "$TMPDIR/plain-a"
  run "$DT_BIN" paste
  [ "$status" -eq 0 ]
  [[ "$output" == "a"$'\n'* ]]
}

@test "new capture replaces only the selected slot" {
  capture old build
  capture retained tests
  capture new build
  run "$DT_BIN" paste build
  [ "$status" -eq 0 ]
  [[ "$output" == "new"$'\n'* ]]
  run "$DT_BIN" paste tests
  [[ "$output" == "retained"$'\n'* ]]
}

@test "clipboard listing and preview do not modify system clipboard" {
  capture sample build
  capture another
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" clipboard
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+1[[:space:]]+6$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+7$'
  run "$DT_BIN" clipboard build
  [ "$status" -eq 0 ]
  [ "$output" = sample ]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "cleanup removes selected slots only and clear all is project-scoped" {
  capture a
  capture b build
  cd "$TMPDIR/project-b"
  capture protected
  cd "$TMPDIR/project-a"
  "$DT_BIN" clipboard --clear build
  run "$DT_BIN" paste build
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = a ]
  "$DT_BIN" clipboard --clear --all
  run "$DT_BIN" clipboard
  [[ "$output" == *"No saved captures"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = protected ]
  cd "$TMPDIR/project-b"
  run "$DT_BIN" paste
  [[ "$output" == "protected"$'\n'* ]]
}

@test "missing captures and invalid slot paths fail safely" {
  run "$DT_BIN" paste
  [ "$status" -ne 0 ]
  [[ "$output" == *"No saved capture"* ]]
  [ ! -e "$MOCK_CLIPBOARD" ]
  run bash -c 'printf unwanted | "$DT_BIN" copy ../escape'
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard --clear ../escape
  [ "$status" -ne 0 ]
}

@test "clipboard failure preserves saved output" {
  export MOCK_FAIL=1
  run bash -c 'printf retained | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [[ "$output" == *retained* ]]
  run "$DT_BIN" clipboard default
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "symlink cache files are rejected without overwriting their targets" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  rm "$log"
  printf protected > "$TMPDIR/target"
  ln -s "$TMPDIR/target" "$log"
  run bash -c 'printf unwanted | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [ "$(cat "$TMPDIR/target")" = protected ]
}

@test "paste ignores redirected input and explicit help does not modify captures" {
  capture saved
  run bash -c 'printf ignored | "$DT_BIN" paste'
  [ "$status" -eq 0 ]
  [[ "$output" == "saved"$'\n'* ]]
  run "$DT_BIN" help copy
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt paste"* ]]
  run "$DT_BIN" help clipboard
  [ "$status" -eq 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = saved ]
  [ "$(cat "$MOCK_CLIPBOARD")" = saved ]
  run "$DT_BIN" list -t share
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^copy[[:space:]]+c$'
  printf '%s\n' "$output" | grep -E '^paste[[:space:]]+v$'
  printf '%s\n' "$output" | grep -E '^clipboard[[:space:]]+cb$'
}

@test "clipboard aliases support default and named captures, replay and cleanup" {
  run bash -c 'printf default-output | "$DT_BIN" c'
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run bash -c 'printf build-output | "$DT_BIN" c build'
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == "build-output"$'\n'* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = build-output ]
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  [[ "$output" == *build* ]]
  run "$DT_BIN" cb --clear build
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -ne 0 ]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
}

@test "all-project listing labels scopes without changing the system clipboard" {
  capture alpha build
  cd "$TMPDIR/project-b"
  capture beta tests
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
  [[ "$output" == *"project-b"*"tests"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "old unnamed project captures remain visible and receive labels on visit" {
  capture old build
  local label
  label="$(find "$TMPDIR/dt-copy-$UID/projects" -name scope.path -type f)"
  rm "$label"
  cd "$TMPDIR/project-b"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Unknown project ("* ]]
  [[ "$output" == *"build"* ]]
  cd "$TMPDIR/project-a"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
}

@test "legacy unscoped capture is visible in the global catalog" {
  capture current
  printf older > "$TMPDIR/dt-copy-$UID/dt-copy.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Legacy unscoped capture"* ]]
}

@test "global catalog skips symlink captures" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  ln -s "$log" "$(dirname "$log")/unsafe.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" != *"unsafe"* ]]
}

@test "terminal browser selection copies and cleans up without an EXIT trap error" {
  capture selected build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -eq 0 ]
  [ "$output" = selected ]
  [ "$(cat "$MOCK_CLIPBOARD")" = selected ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal browser clipboard failure cleans up and preserves original" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Clipboard copy failed"* ]]
  [[ "$output" != *"unbound variable"* ]]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "terminal menu supports multiple selections, invalid input and explicit quit" {
  capture first build
  capture second tests
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "99\n1\n2\nq\n" | browse_menu'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Invalid selection"* ]]
  [[ "$output" == *first* ]]
  [[ "$output" == *second* ]]
  [ "$(printf '%s\n' "$output" | grep -c 'Copied to clipboard.')" -eq 2 ]
  [ "$(cat "$MOCK_CLIPBOARD")" = second ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal menu continues after clipboard failure and exits on Enter" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "1\n1\n\n" | browse_menu'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'Copy failed. Select another capture')" -eq 2 ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "global catalog shows timestamps and single-line bounded previews without copying" {
  capture 'Hello Hoang' build
  capture '01234567890123456789012345678901234567890123456789' tests
  printf 'line one\nline two\t\033[31m' | "$DT_BIN" copy controls
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"PROJECT"* && "$output" == *"UPDATED (LOCAL)"* && "$output" == *"PREVIEW"* ]]
  [[ "$output" == *"Hello Hoang"* ]]
  [[ "$output" == *"0123456789012345678901234567890123456..."* ]]
  [[ "$output" == *"line one line two ?[31m"* ]]
  [[ "$output" != *$'\033'* ]]
  printf '%s\n' "$output" | grep -E '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "wide terminal previews use all remaining columns" {
  capture '01234567890123456789012345678901234567890123456789' build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 160'
  [ "$status" -eq 0 ]
  [[ "$output" == *"01234567890123456789012345678901234567890123456789"* ]]
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 80'
  [ "$status" -eq 0 ]
  [[ "$output" == *"..."* ]]
  printf '%s\n' "$output" | awk 'length($0)>80 {exit 1}'
}

@test "large captures show last line and exact hidden line count" {
  seq 1 12 > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [[ "$output" == * ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}


  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+7
  run "$DT_BIN" clipboard build
  [ "$status" -eq 0 ]
  [ "$output" = sample ]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "cleanup removes selected slots only and clear all is project-scoped" {
  capture a
  capture b build
  cd "$TMPDIR/project-b"
  capture protected
  cd "$TMPDIR/project-a"
  "$DT_BIN" clipboard --clear build
  run "$DT_BIN" paste build
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = a ]
  "$DT_BIN" clipboard --clear --all
  run "$DT_BIN" clipboard
  [[ "$output" == *"No saved captures"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = protected ]
  cd "$TMPDIR/project-b"
  run "$DT_BIN" paste
  [[ "$output" == "protected"$'\n'* ]]
}

@test "missing captures and invalid slot paths fail safely" {
  run "$DT_BIN" paste
  [ "$status" -ne 0 ]
  [[ "$output" == *"No saved capture"* ]]
  [ ! -e "$MOCK_CLIPBOARD" ]
  run bash -c 'printf unwanted | "$DT_BIN" copy ../escape'
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard --clear ../escape
  [ "$status" -ne 0 ]
}

@test "clipboard failure preserves saved output" {
  export MOCK_FAIL=1
  run bash -c 'printf retained | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [[ "$output" == *retained* ]]
  run "$DT_BIN" clipboard default
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "symlink cache files are rejected without overwriting their targets" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  rm "$log"
  printf protected > "$TMPDIR/target"
  ln -s "$TMPDIR/target" "$log"
  run bash -c 'printf unwanted | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [ "$(cat "$TMPDIR/target")" = protected ]
}

@test "paste ignores redirected input and explicit help does not modify captures" {
  capture saved
  run bash -c 'printf ignored | "$DT_BIN" paste'
  [ "$status" -eq 0 ]
  [[ "$output" == "saved"$'\n'* ]]
  run "$DT_BIN" help copy
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt paste"* ]]
  run "$DT_BIN" help clipboard
  [ "$status" -eq 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = saved ]
  [ "$(cat "$MOCK_CLIPBOARD")" = saved ]
  run "$DT_BIN" list -t share
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^copy[[:space:]]+c$'
  printf '%s\n' "$output" | grep -E '^paste[[:space:]]+v$'
  printf '%s\n' "$output" | grep -E '^clipboard[[:space:]]+cb$'
}

@test "clipboard aliases support default and named captures, replay and cleanup" {
  run bash -c 'printf default-output | "$DT_BIN" c'
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run bash -c 'printf build-output | "$DT_BIN" c build'
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == "build-output"$'\n'* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = build-output ]
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  [[ "$output" == *build* ]]
  run "$DT_BIN" cb --clear build
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -ne 0 ]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
}

@test "all-project listing labels scopes without changing the system clipboard" {
  capture alpha build
  cd "$TMPDIR/project-b"
  capture beta tests
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
  [[ "$output" == *"project-b"*"tests"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "old unnamed project captures remain visible and receive labels on visit" {
  capture old build
  local label
  label="$(find "$TMPDIR/dt-copy-$UID/projects" -name scope.path -type f)"
  rm "$label"
  cd "$TMPDIR/project-b"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Unknown project ("* ]]
  [[ "$output" == *"build"* ]]
  cd "$TMPDIR/project-a"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
}

@test "legacy unscoped capture is visible in the global catalog" {
  capture current
  printf older > "$TMPDIR/dt-copy-$UID/dt-copy.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Legacy unscoped capture"* ]]
}

@test "global catalog skips symlink captures" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  ln -s "$log" "$(dirname "$log")/unsafe.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" != *"unsafe"* ]]
}

@test "terminal browser selection copies and cleans up without an EXIT trap error" {
  capture selected build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -eq 0 ]
  [ "$output" = selected ]
  [ "$(cat "$MOCK_CLIPBOARD")" = selected ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal browser clipboard failure cleans up and preserves original" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Clipboard copy failed"* ]]
  [[ "$output" != *"unbound variable"* ]]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "terminal menu supports multiple selections, invalid input and explicit quit" {
  capture first build
  capture second tests
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "99\n1\n2\nq\n" | browse_menu'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Invalid selection"* ]]
  [[ "$output" == *first* ]]
  [[ "$output" == *second* ]]
  [ "$(printf '%s\n' "$output" | grep -c 'Copied to clipboard.')" -eq 2 ]
  [ "$(cat "$MOCK_CLIPBOARD")" = second ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal menu continues after clipboard failure and exits on Enter" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "1\n1\n\n" | browse_menu'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'Copy failed. Select another capture')" -eq 2 ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "global catalog shows timestamps and single-line bounded previews without copying" {
  capture 'Hello Hoang' build
  capture '01234567890123456789012345678901234567890123456789' tests
  printf 'line one\nline two\t\033[31m' | "$DT_BIN" copy controls
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"PROJECT"* && "$output" == *"UPDATED (LOCAL)"* && "$output" == *"PREVIEW"* ]]
  [[ "$output" == *"Hello Hoang"* ]]
  [[ "$output" == *"0123456789012345678901234567890123456..."* ]]
  [[ "$output" == *"line one line two ?[31m"* ]]
  [[ "$output" != *$'\033'* ]]
  printf '%s\n' "$output" | grep -E '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "wide terminal previews use all remaining columns" {
  capture '01234567890123456789012345678901234567890123456789' build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 160'
  [ "$status" -eq 0 ]
  [[ "$output" == *"01234567890123456789012345678901234567890123456789"* ]]
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 80'
  [ "$status" -eq 0 ]
  [[ "$output" == *"..."* ]]
  printf '%s\n' "$output" | awk 'length($0)>80 {exit 1}'
}

@test "large captures show last line and exact hidden line count" {
  seq 1 12 > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [[ "$output" == $'1\n2\n3\n4\n5\n'* ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}


  run "$DT_BIN" clipboard build
  [ "$status" -eq 0 ]
  [ "$output" = sample ]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "cleanup removes selected slots only and clear all is project-scoped" {
  capture a
  capture b build
  cd "$TMPDIR/project-b"
  capture protected
  cd "$TMPDIR/project-a"
  "$DT_BIN" clipboard --clear build
  run "$DT_BIN" paste build
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = a ]
  "$DT_BIN" clipboard --clear --all
  run "$DT_BIN" clipboard
  [[ "$output" == *"No saved captures"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = protected ]
  cd "$TMPDIR/project-b"
  run "$DT_BIN" paste
  [[ "$output" == "protected"$'\n'* ]]
}

@test "missing captures and invalid slot paths fail safely" {
  run "$DT_BIN" paste
  [ "$status" -ne 0 ]
  [[ "$output" == *"No saved capture"* ]]
  [ ! -e "$MOCK_CLIPBOARD" ]
  run bash -c 'printf unwanted | "$DT_BIN" copy ../escape'
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard --clear ../escape
  [ "$status" -ne 0 ]
}

@test "clipboard failure preserves saved output" {
  export MOCK_FAIL=1
  run bash -c 'printf retained | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [[ "$output" == *retained* ]]
  run "$DT_BIN" clipboard default
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "symlink cache files are rejected without overwriting their targets" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  rm "$log"
  printf protected > "$TMPDIR/target"
  ln -s "$TMPDIR/target" "$log"
  run bash -c 'printf unwanted | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [ "$(cat "$TMPDIR/target")" = protected ]
}

@test "paste ignores redirected input and explicit help does not modify captures" {
  capture saved
  run bash -c 'printf ignored | "$DT_BIN" paste'
  [ "$status" -eq 0 ]
  [[ "$output" == "saved"$'\n'* ]]
  run "$DT_BIN" help copy
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt paste"* ]]
  run "$DT_BIN" help clipboard
  [ "$status" -eq 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = saved ]
  [ "$(cat "$MOCK_CLIPBOARD")" = saved ]
  run "$DT_BIN" list -t share
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^copy[[:space:]]+c$'
  printf '%s\n' "$output" | grep -E '^paste[[:space:]]+v$'
  printf '%s\n' "$output" | grep -E '^clipboard[[:space:]]+cb$'
}

@test "clipboard aliases support default and named captures, replay and cleanup" {
  run bash -c 'printf default-output | "$DT_BIN" c'
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run bash -c 'printf build-output | "$DT_BIN" c build'
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == "build-output"$'\n'* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = build-output ]
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  [[ "$output" == *build* ]]
  run "$DT_BIN" cb --clear build
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -ne 0 ]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
}

@test "all-project listing labels scopes without changing the system clipboard" {
  capture alpha build
  cd "$TMPDIR/project-b"
  capture beta tests
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
  [[ "$output" == *"project-b"*"tests"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "old unnamed project captures remain visible and receive labels on visit" {
  capture old build
  local label
  label="$(find "$TMPDIR/dt-copy-$UID/projects" -name scope.path -type f)"
  rm "$label"
  cd "$TMPDIR/project-b"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Unknown project ("* ]]
  [[ "$output" == *"build"* ]]
  cd "$TMPDIR/project-a"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
}

@test "legacy unscoped capture is visible in the global catalog" {
  capture current
  printf older > "$TMPDIR/dt-copy-$UID/dt-copy.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Legacy unscoped capture"* ]]
}

@test "global catalog skips symlink captures" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  ln -s "$log" "$(dirname "$log")/unsafe.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" != *"unsafe"* ]]
}

@test "terminal browser selection copies and cleans up without an EXIT trap error" {
  capture selected build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -eq 0 ]
  [ "$output" = selected ]
  [ "$(cat "$MOCK_CLIPBOARD")" = selected ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal browser clipboard failure cleans up and preserves original" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Clipboard copy failed"* ]]
  [[ "$output" != *"unbound variable"* ]]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "terminal menu supports multiple selections, invalid input and explicit quit" {
  capture first build
  capture second tests
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "99\n1\n2\nq\n" | browse_menu'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Invalid selection"* ]]
  [[ "$output" == *first* ]]
  [[ "$output" == *second* ]]
  [ "$(printf '%s\n' "$output" | grep -c 'Copied to clipboard.')" -eq 2 ]
  [ "$(cat "$MOCK_CLIPBOARD")" = second ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal menu continues after clipboard failure and exits on Enter" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "1\n1\n\n" | browse_menu'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'Copy failed. Select another capture')" -eq 2 ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "global catalog shows timestamps and single-line bounded previews without copying" {
  capture 'Hello Hoang' build
  capture '01234567890123456789012345678901234567890123456789' tests
  printf 'line one\nline two\t\033[31m' | "$DT_BIN" copy controls
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"PROJECT"* && "$output" == *"UPDATED (LOCAL)"* && "$output" == *"PREVIEW"* ]]
  [[ "$output" == *"Hello Hoang"* ]]
  [[ "$output" == *"0123456789012345678901234567890123456..."* ]]
  [[ "$output" == *"line one line two ?[31m"* ]]
  [[ "$output" != *$'\033'* ]]
  printf '%s\n' "$output" | grep -E '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "wide terminal previews use all remaining columns" {
  capture '01234567890123456789012345678901234567890123456789' build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 160'
  [ "$status" -eq 0 ]
  [[ "$output" == *"01234567890123456789012345678901234567890123456789"* ]]
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 80'
  [ "$status" -eq 0 ]
  [[ "$output" == *"..."* ]]
  printf '%s\n' "$output" | awk 'length($0)>80 {exit 1}'
}

@test "large captures show last line and exact hidden line count" {
  seq 1 12 > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [[ "$output" == $'1\n2\n3\n4\n5\n'* ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}


  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+7  run "$DT_BIN" clipboard build
  [ "$status" -eq 0 ]
  [ "$output" = sample ]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "cleanup removes selected slots only and clear all is project-scoped" {
  capture a
  capture b build
  cd "$TMPDIR/project-b"
  capture protected
  cd "$TMPDIR/project-a"
  "$DT_BIN" clipboard --clear build
  run "$DT_BIN" paste build
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = a ]
  "$DT_BIN" clipboard --clear --all
  run "$DT_BIN" clipboard
  [[ "$output" == *"No saved captures"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = protected ]
  cd "$TMPDIR/project-b"
  run "$DT_BIN" paste
  [[ "$output" == "protected"$'\n'* ]]
}

@test "missing captures and invalid slot paths fail safely" {
  run "$DT_BIN" paste
  [ "$status" -ne 0 ]
  [[ "$output" == *"No saved capture"* ]]
  [ ! -e "$MOCK_CLIPBOARD" ]
  run bash -c 'printf unwanted | "$DT_BIN" copy ../escape'
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard --clear ../escape
  [ "$status" -ne 0 ]
}

@test "clipboard failure preserves saved output" {
  export MOCK_FAIL=1
  run bash -c 'printf retained | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [[ "$output" == *retained* ]]
  run "$DT_BIN" clipboard default
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "symlink cache files are rejected without overwriting their targets" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  rm "$log"
  printf protected > "$TMPDIR/target"
  ln -s "$TMPDIR/target" "$log"
  run bash -c 'printf unwanted | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [ "$(cat "$TMPDIR/target")" = protected ]
}

@test "paste ignores redirected input and explicit help does not modify captures" {
  capture saved
  run bash -c 'printf ignored | "$DT_BIN" paste'
  [ "$status" -eq 0 ]
  [[ "$output" == "saved"$'\n'* ]]
  run "$DT_BIN" help copy
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt paste"* ]]
  run "$DT_BIN" help clipboard
  [ "$status" -eq 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = saved ]
  [ "$(cat "$MOCK_CLIPBOARD")" = saved ]
  run "$DT_BIN" list -t share
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^copy[[:space:]]+c$'
  printf '%s\n' "$output" | grep -E '^paste[[:space:]]+v$'
  printf '%s\n' "$output" | grep -E '^clipboard[[:space:]]+cb$'
}

@test "clipboard aliases support default and named captures, replay and cleanup" {
  run bash -c 'printf default-output | "$DT_BIN" c'
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run bash -c 'printf build-output | "$DT_BIN" c build'
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == "build-output"$'\n'* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = build-output ]
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  [[ "$output" == *build* ]]
  run "$DT_BIN" cb --clear build
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -ne 0 ]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
}

@test "all-project listing labels scopes without changing the system clipboard" {
  capture alpha build
  cd "$TMPDIR/project-b"
  capture beta tests
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
  [[ "$output" == *"project-b"*"tests"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "old unnamed project captures remain visible and receive labels on visit" {
  capture old build
  local label
  label="$(find "$TMPDIR/dt-copy-$UID/projects" -name scope.path -type f)"
  rm "$label"
  cd "$TMPDIR/project-b"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Unknown project ("* ]]
  [[ "$output" == *"build"* ]]
  cd "$TMPDIR/project-a"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
}

@test "legacy unscoped capture is visible in the global catalog" {
  capture current
  printf older > "$TMPDIR/dt-copy-$UID/dt-copy.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Legacy unscoped capture"* ]]
}

@test "global catalog skips symlink captures" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  ln -s "$log" "$(dirname "$log")/unsafe.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" != *"unsafe"* ]]
}

@test "terminal browser selection copies and cleans up without an EXIT trap error" {
  capture selected build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -eq 0 ]
  [ "$output" = selected ]
  [ "$(cat "$MOCK_CLIPBOARD")" = selected ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal browser clipboard failure cleans up and preserves original" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Clipboard copy failed"* ]]
  [[ "$output" != *"unbound variable"* ]]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "terminal menu supports multiple selections, invalid input and explicit quit" {
  capture first build
  capture second tests
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "99\n1\n2\nq\n" | browse_menu'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Invalid selection"* ]]
  [[ "$output" == *first* ]]
  [[ "$output" == *second* ]]
  [ "$(printf '%s\n' "$output" | grep -c 'Copied to clipboard.')" -eq 2 ]
  [ "$(cat "$MOCK_CLIPBOARD")" = second ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal menu continues after clipboard failure and exits on Enter" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "1\n1\n\n" | browse_menu'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'Copy failed. Select another capture')" -eq 2 ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "global catalog shows timestamps and single-line bounded previews without copying" {
  capture 'Hello Hoang' build
  capture '01234567890123456789012345678901234567890123456789' tests
  printf 'line one\nline two\t\033[31m' | "$DT_BIN" copy controls
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"PROJECT"* && "$output" == *"UPDATED (LOCAL)"* && "$output" == *"PREVIEW"* ]]
  [[ "$output" == *"Hello Hoang"* ]]
  [[ "$output" == *"0123456789012345678901234567890123456..."* ]]
  [[ "$output" == *"line one line two ?[31m"* ]]
  [[ "$output" != *$'\033'* ]]
  printf '%s\n' "$output" | grep -E '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "wide terminal previews use all remaining columns" {
  capture '01234567890123456789012345678901234567890123456789' build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 160'
  [ "$status" -eq 0 ]
  [[ "$output" == *"01234567890123456789012345678901234567890123456789"* ]]
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 80'
  [ "$status" -eq 0 ]
  [[ "$output" == *"..."* ]]
  printf '%s\n' "$output" | awk 'length($0)>80 {exit 1}'
}

@test "large captures show last line and exact hidden line count" {
  seq 1 12 > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [[ "$output" == $'1\n2\n3\n4\n5\n'* ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}


  run "$DT_BIN" clipboard build
  [ "$status" -eq 0 ]
  [ "$output" = sample ]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "cleanup removes selected slots only and clear all is project-scoped" {
  capture a
  capture b build
  cd "$TMPDIR/project-b"
  capture protected
  cd "$TMPDIR/project-a"
  "$DT_BIN" clipboard --clear build
  run "$DT_BIN" paste build
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = a ]
  "$DT_BIN" clipboard --clear --all
  run "$DT_BIN" clipboard
  [[ "$output" == *"No saved captures"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = protected ]
  cd "$TMPDIR/project-b"
  run "$DT_BIN" paste
  [[ "$output" == "protected"$'\n'* ]]
}

@test "missing captures and invalid slot paths fail safely" {
  run "$DT_BIN" paste
  [ "$status" -ne 0 ]
  [[ "$output" == *"No saved capture"* ]]
  [ ! -e "$MOCK_CLIPBOARD" ]
  run bash -c 'printf unwanted | "$DT_BIN" copy ../escape'
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard --clear ../escape
  [ "$status" -ne 0 ]
}

@test "clipboard failure preserves saved output" {
  export MOCK_FAIL=1
  run bash -c 'printf retained | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [[ "$output" == *retained* ]]
  run "$DT_BIN" clipboard default
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "symlink cache files are rejected without overwriting their targets" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  rm "$log"
  printf protected > "$TMPDIR/target"
  ln -s "$TMPDIR/target" "$log"
  run bash -c 'printf unwanted | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [ "$(cat "$TMPDIR/target")" = protected ]
}

@test "paste ignores redirected input and explicit help does not modify captures" {
  capture saved
  run bash -c 'printf ignored | "$DT_BIN" paste'
  [ "$status" -eq 0 ]
  [[ "$output" == "saved"$'\n'* ]]
  run "$DT_BIN" help copy
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt paste"* ]]
  run "$DT_BIN" help clipboard
  [ "$status" -eq 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = saved ]
  [ "$(cat "$MOCK_CLIPBOARD")" = saved ]
  run "$DT_BIN" list -t share
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^copy[[:space:]]+c$'
  printf '%s\n' "$output" | grep -E '^paste[[:space:]]+v$'
  printf '%s\n' "$output" | grep -E '^clipboard[[:space:]]+cb$'
}

@test "clipboard aliases support default and named captures, replay and cleanup" {
  run bash -c 'printf default-output | "$DT_BIN" c'
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run bash -c 'printf build-output | "$DT_BIN" c build'
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == "build-output"$'\n'* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = build-output ]
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  [[ "$output" == *build* ]]
  run "$DT_BIN" cb --clear build
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -ne 0 ]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
}

@test "all-project listing labels scopes without changing the system clipboard" {
  capture alpha build
  cd "$TMPDIR/project-b"
  capture beta tests
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
  [[ "$output" == *"project-b"*"tests"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "old unnamed project captures remain visible and receive labels on visit" {
  capture old build
  local label
  label="$(find "$TMPDIR/dt-copy-$UID/projects" -name scope.path -type f)"
  rm "$label"
  cd "$TMPDIR/project-b"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Unknown project ("* ]]
  [[ "$output" == *"build"* ]]
  cd "$TMPDIR/project-a"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
}

@test "legacy unscoped capture is visible in the global catalog" {
  capture current
  printf older > "$TMPDIR/dt-copy-$UID/dt-copy.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Legacy unscoped capture"* ]]
}

@test "global catalog skips symlink captures" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  ln -s "$log" "$(dirname "$log")/unsafe.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" != *"unsafe"* ]]
}

@test "terminal browser selection copies and cleans up without an EXIT trap error" {
  capture selected build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -eq 0 ]
  [ "$output" = selected ]
  [ "$(cat "$MOCK_CLIPBOARD")" = selected ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal browser clipboard failure cleans up and preserves original" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Clipboard copy failed"* ]]
  [[ "$output" != *"unbound variable"* ]]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "terminal menu supports multiple selections, invalid input and explicit quit" {
  capture first build
  capture second tests
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "99\n1\n2\nq\n" | browse_menu'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Invalid selection"* ]]
  [[ "$output" == *first* ]]
  [[ "$output" == *second* ]]
  [ "$(printf '%s\n' "$output" | grep -c 'Copied to clipboard.')" -eq 2 ]
  [ "$(cat "$MOCK_CLIPBOARD")" = second ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal menu continues after clipboard failure and exits on Enter" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "1\n1\n\n" | browse_menu'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'Copy failed. Select another capture')" -eq 2 ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "global catalog shows timestamps and single-line bounded previews without copying" {
  capture 'Hello Hoang' build
  capture '01234567890123456789012345678901234567890123456789' tests
  printf 'line one\nline two\t\033[31m' | "$DT_BIN" copy controls
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"PROJECT"* && "$output" == *"UPDATED (LOCAL)"* && "$output" == *"PREVIEW"* ]]
  [[ "$output" == *"Hello Hoang"* ]]
  [[ "$output" == *"0123456789012345678901234567890123456..."* ]]
  [[ "$output" == *"line one line two ?[31m"* ]]
  [[ "$output" != *$'\033'* ]]
  printf '%s\n' "$output" | grep -E '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "wide terminal previews use all remaining columns" {
  capture '01234567890123456789012345678901234567890123456789' build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 160'
  [ "$status" -eq 0 ]
  [[ "$output" == *"01234567890123456789012345678901234567890123456789"* ]]
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 80'
  [ "$status" -eq 0 ]
  [[ "$output" == *"..."* ]]
  printf '%s\n' "$output" | awk 'length($0)>80 {exit 1}'
}

@test "large captures show last line and exact hidden line count" {
  seq 1 12 > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [[ "$output" == $'1\n2\n3\n4\n5\n'* ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

12\n'* ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}


  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+7
  run "$DT_BIN" clipboard build
  [ "$status" -eq 0 ]
  [ "$output" = sample ]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "cleanup removes selected slots only and clear all is project-scoped" {
  capture a
  capture b build
  cd "$TMPDIR/project-b"
  capture protected
  cd "$TMPDIR/project-a"
  "$DT_BIN" clipboard --clear build
  run "$DT_BIN" paste build
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = a ]
  "$DT_BIN" clipboard --clear --all
  run "$DT_BIN" clipboard
  [[ "$output" == *"No saved captures"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = protected ]
  cd "$TMPDIR/project-b"
  run "$DT_BIN" paste
  [[ "$output" == "protected"$'\n'* ]]
}

@test "missing captures and invalid slot paths fail safely" {
  run "$DT_BIN" paste
  [ "$status" -ne 0 ]
  [[ "$output" == *"No saved capture"* ]]
  [ ! -e "$MOCK_CLIPBOARD" ]
  run bash -c 'printf unwanted | "$DT_BIN" copy ../escape'
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard --clear ../escape
  [ "$status" -ne 0 ]
}

@test "clipboard failure preserves saved output" {
  export MOCK_FAIL=1
  run bash -c 'printf retained | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [[ "$output" == *retained* ]]
  run "$DT_BIN" clipboard default
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "symlink cache files are rejected without overwriting their targets" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  rm "$log"
  printf protected > "$TMPDIR/target"
  ln -s "$TMPDIR/target" "$log"
  run bash -c 'printf unwanted | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [ "$(cat "$TMPDIR/target")" = protected ]
}

@test "paste ignores redirected input and explicit help does not modify captures" {
  capture saved
  run bash -c 'printf ignored | "$DT_BIN" paste'
  [ "$status" -eq 0 ]
  [[ "$output" == "saved"$'\n'* ]]
  run "$DT_BIN" help copy
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt paste"* ]]
  run "$DT_BIN" help clipboard
  [ "$status" -eq 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = saved ]
  [ "$(cat "$MOCK_CLIPBOARD")" = saved ]
  run "$DT_BIN" list -t share
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^copy[[:space:]]+c$'
  printf '%s\n' "$output" | grep -E '^paste[[:space:]]+v$'
  printf '%s\n' "$output" | grep -E '^clipboard[[:space:]]+cb$'
}

@test "clipboard aliases support default and named captures, replay and cleanup" {
  run bash -c 'printf default-output | "$DT_BIN" c'
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run bash -c 'printf build-output | "$DT_BIN" c build'
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == "build-output"$'\n'* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = build-output ]
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  [[ "$output" == *build* ]]
  run "$DT_BIN" cb --clear build
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -ne 0 ]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
}

@test "all-project listing labels scopes without changing the system clipboard" {
  capture alpha build
  cd "$TMPDIR/project-b"
  capture beta tests
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
  [[ "$output" == *"project-b"*"tests"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "old unnamed project captures remain visible and receive labels on visit" {
  capture old build
  local label
  label="$(find "$TMPDIR/dt-copy-$UID/projects" -name scope.path -type f)"
  rm "$label"
  cd "$TMPDIR/project-b"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Unknown project ("* ]]
  [[ "$output" == *"build"* ]]
  cd "$TMPDIR/project-a"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
}

@test "legacy unscoped capture is visible in the global catalog" {
  capture current
  printf older > "$TMPDIR/dt-copy-$UID/dt-copy.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Legacy unscoped capture"* ]]
}

@test "global catalog skips symlink captures" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  ln -s "$log" "$(dirname "$log")/unsafe.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" != *"unsafe"* ]]
}

@test "terminal browser selection copies and cleans up without an EXIT trap error" {
  capture selected build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -eq 0 ]
  [ "$output" = selected ]
  [ "$(cat "$MOCK_CLIPBOARD")" = selected ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal browser clipboard failure cleans up and preserves original" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Clipboard copy failed"* ]]
  [[ "$output" != *"unbound variable"* ]]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "terminal menu supports multiple selections, invalid input and explicit quit" {
  capture first build
  capture second tests
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "99\n1\n2\nq\n" | browse_menu'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Invalid selection"* ]]
  [[ "$output" == *first* ]]
  [[ "$output" == *second* ]]
  [ "$(printf '%s\n' "$output" | grep -c 'Copied to clipboard.')" -eq 2 ]
  [ "$(cat "$MOCK_CLIPBOARD")" = second ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal menu continues after clipboard failure and exits on Enter" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "1\n1\n\n" | browse_menu'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'Copy failed. Select another capture')" -eq 2 ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "global catalog shows timestamps and single-line bounded previews without copying" {
  capture 'Hello Hoang' build
  capture '01234567890123456789012345678901234567890123456789' tests
  printf 'line one\nline two\t\033[31m' | "$DT_BIN" copy controls
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"PROJECT"* && "$output" == *"UPDATED (LOCAL)"* && "$output" == *"PREVIEW"* ]]
  [[ "$output" == *"Hello Hoang"* ]]
  [[ "$output" == *"0123456789012345678901234567890123456..."* ]]
  [[ "$output" == *"line one line two ?[31m"* ]]
  [[ "$output" != *$'\033'* ]]
  printf '%s\n' "$output" | grep -E '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "wide terminal previews use all remaining columns" {
  capture '01234567890123456789012345678901234567890123456789' build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 160'
  [ "$status" -eq 0 ]
  [[ "$output" == *"01234567890123456789012345678901234567890123456789"* ]]
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 80'
  [ "$status" -eq 0 ]
  [[ "$output" == *"..."* ]]
  printf '%s\n' "$output" | awk 'length($0)>80 {exit 1}'
}

@test "large captures show last line and exact hidden line count" {
  seq 1 12 > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [[ "$output" == * ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}


  run "$DT_BIN" clipboard build
  [ "$status" -eq 0 ]
  [ "$output" = sample ]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "cleanup removes selected slots only and clear all is project-scoped" {
  capture a
  capture b build
  cd "$TMPDIR/project-b"
  capture protected
  cd "$TMPDIR/project-a"
  "$DT_BIN" clipboard --clear build
  run "$DT_BIN" paste build
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = a ]
  "$DT_BIN" clipboard --clear --all
  run "$DT_BIN" clipboard
  [[ "$output" == *"No saved captures"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = protected ]
  cd "$TMPDIR/project-b"
  run "$DT_BIN" paste
  [[ "$output" == "protected"$'\n'* ]]
}

@test "missing captures and invalid slot paths fail safely" {
  run "$DT_BIN" paste
  [ "$status" -ne 0 ]
  [[ "$output" == *"No saved capture"* ]]
  [ ! -e "$MOCK_CLIPBOARD" ]
  run bash -c 'printf unwanted | "$DT_BIN" copy ../escape'
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard --clear ../escape
  [ "$status" -ne 0 ]
}

@test "clipboard failure preserves saved output" {
  export MOCK_FAIL=1
  run bash -c 'printf retained | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [[ "$output" == *retained* ]]
  run "$DT_BIN" clipboard default
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "symlink cache files are rejected without overwriting their targets" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  rm "$log"
  printf protected > "$TMPDIR/target"
  ln -s "$TMPDIR/target" "$log"
  run bash -c 'printf unwanted | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [ "$(cat "$TMPDIR/target")" = protected ]
}

@test "paste ignores redirected input and explicit help does not modify captures" {
  capture saved
  run bash -c 'printf ignored | "$DT_BIN" paste'
  [ "$status" -eq 0 ]
  [[ "$output" == "saved"$'\n'* ]]
  run "$DT_BIN" help copy
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt paste"* ]]
  run "$DT_BIN" help clipboard
  [ "$status" -eq 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = saved ]
  [ "$(cat "$MOCK_CLIPBOARD")" = saved ]
  run "$DT_BIN" list -t share
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^copy[[:space:]]+c$'
  printf '%s\n' "$output" | grep -E '^paste[[:space:]]+v$'
  printf '%s\n' "$output" | grep -E '^clipboard[[:space:]]+cb$'
}

@test "clipboard aliases support default and named captures, replay and cleanup" {
  run bash -c 'printf default-output | "$DT_BIN" c'
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run bash -c 'printf build-output | "$DT_BIN" c build'
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == "build-output"$'\n'* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = build-output ]
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  [[ "$output" == *build* ]]
  run "$DT_BIN" cb --clear build
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -ne 0 ]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
}

@test "all-project listing labels scopes without changing the system clipboard" {
  capture alpha build
  cd "$TMPDIR/project-b"
  capture beta tests
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
  [[ "$output" == *"project-b"*"tests"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "old unnamed project captures remain visible and receive labels on visit" {
  capture old build
  local label
  label="$(find "$TMPDIR/dt-copy-$UID/projects" -name scope.path -type f)"
  rm "$label"
  cd "$TMPDIR/project-b"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Unknown project ("* ]]
  [[ "$output" == *"build"* ]]
  cd "$TMPDIR/project-a"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
}

@test "legacy unscoped capture is visible in the global catalog" {
  capture current
  printf older > "$TMPDIR/dt-copy-$UID/dt-copy.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Legacy unscoped capture"* ]]
}

@test "global catalog skips symlink captures" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  ln -s "$log" "$(dirname "$log")/unsafe.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" != *"unsafe"* ]]
}

@test "terminal browser selection copies and cleans up without an EXIT trap error" {
  capture selected build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -eq 0 ]
  [ "$output" = selected ]
  [ "$(cat "$MOCK_CLIPBOARD")" = selected ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal browser clipboard failure cleans up and preserves original" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Clipboard copy failed"* ]]
  [[ "$output" != *"unbound variable"* ]]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "terminal menu supports multiple selections, invalid input and explicit quit" {
  capture first build
  capture second tests
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "99\n1\n2\nq\n" | browse_menu'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Invalid selection"* ]]
  [[ "$output" == *first* ]]
  [[ "$output" == *second* ]]
  [ "$(printf '%s\n' "$output" | grep -c 'Copied to clipboard.')" -eq 2 ]
  [ "$(cat "$MOCK_CLIPBOARD")" = second ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal menu continues after clipboard failure and exits on Enter" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "1\n1\n\n" | browse_menu'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'Copy failed. Select another capture')" -eq 2 ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "global catalog shows timestamps and single-line bounded previews without copying" {
  capture 'Hello Hoang' build
  capture '01234567890123456789012345678901234567890123456789' tests
  printf 'line one\nline two\t\033[31m' | "$DT_BIN" copy controls
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"PROJECT"* && "$output" == *"UPDATED (LOCAL)"* && "$output" == *"PREVIEW"* ]]
  [[ "$output" == *"Hello Hoang"* ]]
  [[ "$output" == *"0123456789012345678901234567890123456..."* ]]
  [[ "$output" == *"line one line two ?[31m"* ]]
  [[ "$output" != *$'\033'* ]]
  printf '%s\n' "$output" | grep -E '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "wide terminal previews use all remaining columns" {
  capture '01234567890123456789012345678901234567890123456789' build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 160'
  [ "$status" -eq 0 ]
  [[ "$output" == *"01234567890123456789012345678901234567890123456789"* ]]
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 80'
  [ "$status" -eq 0 ]
  [[ "$output" == *"..."* ]]
  printf '%s\n' "$output" | awk 'length($0)>80 {exit 1}'
}

@test "large captures show last line and exact hidden line count" {
  seq 1 12 > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [[ "$output" == $'1\n2\n3\n4\n5\n'* ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}


  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+7  run "$DT_BIN" clipboard build
  [ "$status" -eq 0 ]
  [ "$output" = sample ]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "cleanup removes selected slots only and clear all is project-scoped" {
  capture a
  capture b build
  cd "$TMPDIR/project-b"
  capture protected
  cd "$TMPDIR/project-a"
  "$DT_BIN" clipboard --clear build
  run "$DT_BIN" paste build
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = a ]
  "$DT_BIN" clipboard --clear --all
  run "$DT_BIN" clipboard
  [[ "$output" == *"No saved captures"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = protected ]
  cd "$TMPDIR/project-b"
  run "$DT_BIN" paste
  [[ "$output" == "protected"$'\n'* ]]
}

@test "missing captures and invalid slot paths fail safely" {
  run "$DT_BIN" paste
  [ "$status" -ne 0 ]
  [[ "$output" == *"No saved capture"* ]]
  [ ! -e "$MOCK_CLIPBOARD" ]
  run bash -c 'printf unwanted | "$DT_BIN" copy ../escape'
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard --clear ../escape
  [ "$status" -ne 0 ]
}

@test "clipboard failure preserves saved output" {
  export MOCK_FAIL=1
  run bash -c 'printf retained | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [[ "$output" == *retained* ]]
  run "$DT_BIN" clipboard default
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "symlink cache files are rejected without overwriting their targets" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  rm "$log"
  printf protected > "$TMPDIR/target"
  ln -s "$TMPDIR/target" "$log"
  run bash -c 'printf unwanted | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [ "$(cat "$TMPDIR/target")" = protected ]
}

@test "paste ignores redirected input and explicit help does not modify captures" {
  capture saved
  run bash -c 'printf ignored | "$DT_BIN" paste'
  [ "$status" -eq 0 ]
  [[ "$output" == "saved"$'\n'* ]]
  run "$DT_BIN" help copy
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt paste"* ]]
  run "$DT_BIN" help clipboard
  [ "$status" -eq 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = saved ]
  [ "$(cat "$MOCK_CLIPBOARD")" = saved ]
  run "$DT_BIN" list -t share
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^copy[[:space:]]+c$'
  printf '%s\n' "$output" | grep -E '^paste[[:space:]]+v$'
  printf '%s\n' "$output" | grep -E '^clipboard[[:space:]]+cb$'
}

@test "clipboard aliases support default and named captures, replay and cleanup" {
  run bash -c 'printf default-output | "$DT_BIN" c'
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run bash -c 'printf build-output | "$DT_BIN" c build'
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == "build-output"$'\n'* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = build-output ]
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  [[ "$output" == *build* ]]
  run "$DT_BIN" cb --clear build
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -ne 0 ]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
}

@test "all-project listing labels scopes without changing the system clipboard" {
  capture alpha build
  cd "$TMPDIR/project-b"
  capture beta tests
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
  [[ "$output" == *"project-b"*"tests"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "old unnamed project captures remain visible and receive labels on visit" {
  capture old build
  local label
  label="$(find "$TMPDIR/dt-copy-$UID/projects" -name scope.path -type f)"
  rm "$label"
  cd "$TMPDIR/project-b"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Unknown project ("* ]]
  [[ "$output" == *"build"* ]]
  cd "$TMPDIR/project-a"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
}

@test "legacy unscoped capture is visible in the global catalog" {
  capture current
  printf older > "$TMPDIR/dt-copy-$UID/dt-copy.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Legacy unscoped capture"* ]]
}

@test "global catalog skips symlink captures" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  ln -s "$log" "$(dirname "$log")/unsafe.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" != *"unsafe"* ]]
}

@test "terminal browser selection copies and cleans up without an EXIT trap error" {
  capture selected build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -eq 0 ]
  [ "$output" = selected ]
  [ "$(cat "$MOCK_CLIPBOARD")" = selected ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal browser clipboard failure cleans up and preserves original" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Clipboard copy failed"* ]]
  [[ "$output" != *"unbound variable"* ]]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "terminal menu supports multiple selections, invalid input and explicit quit" {
  capture first build
  capture second tests
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "99\n1\n2\nq\n" | browse_menu'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Invalid selection"* ]]
  [[ "$output" == *first* ]]
  [[ "$output" == *second* ]]
  [ "$(printf '%s\n' "$output" | grep -c 'Copied to clipboard.')" -eq 2 ]
  [ "$(cat "$MOCK_CLIPBOARD")" = second ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal menu continues after clipboard failure and exits on Enter" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "1\n1\n\n" | browse_menu'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'Copy failed. Select another capture')" -eq 2 ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "global catalog shows timestamps and single-line bounded previews without copying" {
  capture 'Hello Hoang' build
  capture '01234567890123456789012345678901234567890123456789' tests
  printf 'line one\nline two\t\033[31m' | "$DT_BIN" copy controls
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"PROJECT"* && "$output" == *"UPDATED (LOCAL)"* && "$output" == *"PREVIEW"* ]]
  [[ "$output" == *"Hello Hoang"* ]]
  [[ "$output" == *"0123456789012345678901234567890123456..."* ]]
  [[ "$output" == *"line one line two ?[31m"* ]]
  [[ "$output" != *$'\033'* ]]
  printf '%s\n' "$output" | grep -E '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "wide terminal previews use all remaining columns" {
  capture '01234567890123456789012345678901234567890123456789' build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 160'
  [ "$status" -eq 0 ]
  [[ "$output" == *"01234567890123456789012345678901234567890123456789"* ]]
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 80'
  [ "$status" -eq 0 ]
  [[ "$output" == *"..."* ]]
  printf '%s\n' "$output" | awk 'length($0)>80 {exit 1}'
}

@test "large captures show last line and exact hidden line count" {
  seq 1 12 > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [[ "$output" == $'1\n2\n3\n4\n5\n'* ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}


  run "$DT_BIN" clipboard build
  [ "$status" -eq 0 ]
  [ "$output" = sample ]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "cleanup removes selected slots only and clear all is project-scoped" {
  capture a
  capture b build
  cd "$TMPDIR/project-b"
  capture protected
  cd "$TMPDIR/project-a"
  "$DT_BIN" clipboard --clear build
  run "$DT_BIN" paste build
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = a ]
  "$DT_BIN" clipboard --clear --all
  run "$DT_BIN" clipboard
  [[ "$output" == *"No saved captures"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = protected ]
  cd "$TMPDIR/project-b"
  run "$DT_BIN" paste
  [[ "$output" == "protected"$'\n'* ]]
}

@test "missing captures and invalid slot paths fail safely" {
  run "$DT_BIN" paste
  [ "$status" -ne 0 ]
  [[ "$output" == *"No saved capture"* ]]
  [ ! -e "$MOCK_CLIPBOARD" ]
  run bash -c 'printf unwanted | "$DT_BIN" copy ../escape'
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard --clear ../escape
  [ "$status" -ne 0 ]
}

@test "clipboard failure preserves saved output" {
  export MOCK_FAIL=1
  run bash -c 'printf retained | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [[ "$output" == *retained* ]]
  run "$DT_BIN" clipboard default
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "symlink cache files are rejected without overwriting their targets" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  rm "$log"
  printf protected > "$TMPDIR/target"
  ln -s "$TMPDIR/target" "$log"
  run bash -c 'printf unwanted | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [ "$(cat "$TMPDIR/target")" = protected ]
}

@test "paste ignores redirected input and explicit help does not modify captures" {
  capture saved
  run bash -c 'printf ignored | "$DT_BIN" paste'
  [ "$status" -eq 0 ]
  [[ "$output" == "saved"$'\n'* ]]
  run "$DT_BIN" help copy
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt paste"* ]]
  run "$DT_BIN" help clipboard
  [ "$status" -eq 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = saved ]
  [ "$(cat "$MOCK_CLIPBOARD")" = saved ]
  run "$DT_BIN" list -t share
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^copy[[:space:]]+c$'
  printf '%s\n' "$output" | grep -E '^paste[[:space:]]+v$'
  printf '%s\n' "$output" | grep -E '^clipboard[[:space:]]+cb$'
}

@test "clipboard aliases support default and named captures, replay and cleanup" {
  run bash -c 'printf default-output | "$DT_BIN" c'
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run bash -c 'printf build-output | "$DT_BIN" c build'
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == "build-output"$'\n'* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = build-output ]
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  [[ "$output" == *build* ]]
  run "$DT_BIN" cb --clear build
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -ne 0 ]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
}

@test "all-project listing labels scopes without changing the system clipboard" {
  capture alpha build
  cd "$TMPDIR/project-b"
  capture beta tests
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
  [[ "$output" == *"project-b"*"tests"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "old unnamed project captures remain visible and receive labels on visit" {
  capture old build
  local label
  label="$(find "$TMPDIR/dt-copy-$UID/projects" -name scope.path -type f)"
  rm "$label"
  cd "$TMPDIR/project-b"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Unknown project ("* ]]
  [[ "$output" == *"build"* ]]
  cd "$TMPDIR/project-a"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
}

@test "legacy unscoped capture is visible in the global catalog" {
  capture current
  printf older > "$TMPDIR/dt-copy-$UID/dt-copy.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Legacy unscoped capture"* ]]
}

@test "global catalog skips symlink captures" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  ln -s "$log" "$(dirname "$log")/unsafe.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" != *"unsafe"* ]]
}

@test "terminal browser selection copies and cleans up without an EXIT trap error" {
  capture selected build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -eq 0 ]
  [ "$output" = selected ]
  [ "$(cat "$MOCK_CLIPBOARD")" = selected ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal browser clipboard failure cleans up and preserves original" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Clipboard copy failed"* ]]
  [[ "$output" != *"unbound variable"* ]]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "terminal menu supports multiple selections, invalid input and explicit quit" {
  capture first build
  capture second tests
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "99\n1\n2\nq\n" | browse_menu'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Invalid selection"* ]]
  [[ "$output" == *first* ]]
  [[ "$output" == *second* ]]
  [ "$(printf '%s\n' "$output" | grep -c 'Copied to clipboard.')" -eq 2 ]
  [ "$(cat "$MOCK_CLIPBOARD")" = second ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal menu continues after clipboard failure and exits on Enter" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "1\n1\n\n" | browse_menu'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'Copy failed. Select another capture')" -eq 2 ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "global catalog shows timestamps and single-line bounded previews without copying" {
  capture 'Hello Hoang' build
  capture '01234567890123456789012345678901234567890123456789' tests
  printf 'line one\nline two\t\033[31m' | "$DT_BIN" copy controls
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"PROJECT"* && "$output" == *"UPDATED (LOCAL)"* && "$output" == *"PREVIEW"* ]]
  [[ "$output" == *"Hello Hoang"* ]]
  [[ "$output" == *"0123456789012345678901234567890123456..."* ]]
  [[ "$output" == *"line one line two ?[31m"* ]]
  [[ "$output" != *$'\033'* ]]
  printf '%s\n' "$output" | grep -E '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "wide terminal previews use all remaining columns" {
  capture '01234567890123456789012345678901234567890123456789' build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 160'
  [ "$status" -eq 0 ]
  [[ "$output" == *"01234567890123456789012345678901234567890123456789"* ]]
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 80'
  [ "$status" -eq 0 ]
  [[ "$output" == *"..."* ]]
  printf '%s\n' "$output" | awk 'length($0)>80 {exit 1}'
}

@test "large captures show last line and exact hidden line count" {
  seq 1 12 > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [[ "$output" == $'1\n2\n3\n4\n5\n'* ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

12\n'* ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}


  run "$DT_BIN" clipboard build
  [ "$status" -eq 0 ]
  [ "$output" = sample ]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "cleanup removes selected slots only and clear all is project-scoped" {
  capture a
  capture b build
  cd "$TMPDIR/project-b"
  capture protected
  cd "$TMPDIR/project-a"
  "$DT_BIN" clipboard --clear build
  run "$DT_BIN" paste build
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = a ]
  "$DT_BIN" clipboard --clear --all
  run "$DT_BIN" clipboard
  [[ "$output" == *"No saved captures"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = protected ]
  cd "$TMPDIR/project-b"
  run "$DT_BIN" paste
  [[ "$output" == "protected"$'\n'* ]]
}

@test "missing captures and invalid slot paths fail safely" {
  run "$DT_BIN" paste
  [ "$status" -ne 0 ]
  [[ "$output" == *"No saved capture"* ]]
  [ ! -e "$MOCK_CLIPBOARD" ]
  run bash -c 'printf unwanted | "$DT_BIN" copy ../escape'
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard --clear ../escape
  [ "$status" -ne 0 ]
}

@test "clipboard failure preserves saved output" {
  export MOCK_FAIL=1
  run bash -c 'printf retained | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [[ "$output" == *retained* ]]
  run "$DT_BIN" clipboard default
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "symlink cache files are rejected without overwriting their targets" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  rm "$log"
  printf protected > "$TMPDIR/target"
  ln -s "$TMPDIR/target" "$log"
  run bash -c 'printf unwanted | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [ "$(cat "$TMPDIR/target")" = protected ]
}

@test "paste ignores redirected input and explicit help does not modify captures" {
  capture saved
  run bash -c 'printf ignored | "$DT_BIN" paste'
  [ "$status" -eq 0 ]
  [[ "$output" == "saved"$'\n'* ]]
  run "$DT_BIN" help copy
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt paste"* ]]
  run "$DT_BIN" help clipboard
  [ "$status" -eq 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = saved ]
  [ "$(cat "$MOCK_CLIPBOARD")" = saved ]
  run "$DT_BIN" list -t share
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^copy[[:space:]]+c$'
  printf '%s\n' "$output" | grep -E '^paste[[:space:]]+v$'
  printf '%s\n' "$output" | grep -E '^clipboard[[:space:]]+cb$'
}

@test "clipboard aliases support default and named captures, replay and cleanup" {
  run bash -c 'printf default-output | "$DT_BIN" c'
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run bash -c 'printf build-output | "$DT_BIN" c build'
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == "build-output"$'\n'* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = build-output ]
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  [[ "$output" == *build* ]]
  run "$DT_BIN" cb --clear build
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -ne 0 ]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
}

@test "all-project listing labels scopes without changing the system clipboard" {
  capture alpha build
  cd "$TMPDIR/project-b"
  capture beta tests
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
  [[ "$output" == *"project-b"*"tests"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "old unnamed project captures remain visible and receive labels on visit" {
  capture old build
  local label
  label="$(find "$TMPDIR/dt-copy-$UID/projects" -name scope.path -type f)"
  rm "$label"
  cd "$TMPDIR/project-b"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Unknown project ("* ]]
  [[ "$output" == *"build"* ]]
  cd "$TMPDIR/project-a"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
}

@test "legacy unscoped capture is visible in the global catalog" {
  capture current
  printf older > "$TMPDIR/dt-copy-$UID/dt-copy.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Legacy unscoped capture"* ]]
}

@test "global catalog skips symlink captures" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  ln -s "$log" "$(dirname "$log")/unsafe.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" != *"unsafe"* ]]
}

@test "terminal browser selection copies and cleans up without an EXIT trap error" {
  capture selected build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -eq 0 ]
  [ "$output" = selected ]
  [ "$(cat "$MOCK_CLIPBOARD")" = selected ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal browser clipboard failure cleans up and preserves original" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Clipboard copy failed"* ]]
  [[ "$output" != *"unbound variable"* ]]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "terminal menu supports multiple selections, invalid input and explicit quit" {
  capture first build
  capture second tests
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "99\n1\n2\nq\n" | browse_menu'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Invalid selection"* ]]
  [[ "$output" == *first* ]]
  [[ "$output" == *second* ]]
  [ "$(printf '%s\n' "$output" | grep -c 'Copied to clipboard.')" -eq 2 ]
  [ "$(cat "$MOCK_CLIPBOARD")" = second ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal menu continues after clipboard failure and exits on Enter" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "1\n1\n\n" | browse_menu'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'Copy failed. Select another capture')" -eq 2 ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "global catalog shows timestamps and single-line bounded previews without copying" {
  capture 'Hello Hoang' build
  capture '01234567890123456789012345678901234567890123456789' tests
  printf 'line one\nline two\t\033[31m' | "$DT_BIN" copy controls
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"PROJECT"* && "$output" == *"UPDATED (LOCAL)"* && "$output" == *"PREVIEW"* ]]
  [[ "$output" == *"Hello Hoang"* ]]
  [[ "$output" == *"0123456789012345678901234567890123456..."* ]]
  [[ "$output" == *"line one line two ?[31m"* ]]
  [[ "$output" != *$'\033'* ]]
  printf '%s\n' "$output" | grep -E '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "wide terminal previews use all remaining columns" {
  capture '01234567890123456789012345678901234567890123456789' build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 160'
  [ "$status" -eq 0 ]
  [[ "$output" == *"01234567890123456789012345678901234567890123456789"* ]]
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 80'
  [ "$status" -eq 0 ]
  [[ "$output" == *"..."* ]]
  printf '%s\n' "$output" | awk 'length($0)>80 {exit 1}'
}

@test "large captures show last line and exact hidden line count" {
  seq 1 12 > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [[ "$output" == * ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}


  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+7  run "$DT_BIN" clipboard build
  [ "$status" -eq 0 ]
  [ "$output" = sample ]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "cleanup removes selected slots only and clear all is project-scoped" {
  capture a
  capture b build
  cd "$TMPDIR/project-b"
  capture protected
  cd "$TMPDIR/project-a"
  "$DT_BIN" clipboard --clear build
  run "$DT_BIN" paste build
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = a ]
  "$DT_BIN" clipboard --clear --all
  run "$DT_BIN" clipboard
  [[ "$output" == *"No saved captures"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = protected ]
  cd "$TMPDIR/project-b"
  run "$DT_BIN" paste
  [[ "$output" == "protected"$'\n'* ]]
}

@test "missing captures and invalid slot paths fail safely" {
  run "$DT_BIN" paste
  [ "$status" -ne 0 ]
  [[ "$output" == *"No saved capture"* ]]
  [ ! -e "$MOCK_CLIPBOARD" ]
  run bash -c 'printf unwanted | "$DT_BIN" copy ../escape'
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard --clear ../escape
  [ "$status" -ne 0 ]
}

@test "clipboard failure preserves saved output" {
  export MOCK_FAIL=1
  run bash -c 'printf retained | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [[ "$output" == *retained* ]]
  run "$DT_BIN" clipboard default
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "symlink cache files are rejected without overwriting their targets" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  rm "$log"
  printf protected > "$TMPDIR/target"
  ln -s "$TMPDIR/target" "$log"
  run bash -c 'printf unwanted | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [ "$(cat "$TMPDIR/target")" = protected ]
}

@test "paste ignores redirected input and explicit help does not modify captures" {
  capture saved
  run bash -c 'printf ignored | "$DT_BIN" paste'
  [ "$status" -eq 0 ]
  [[ "$output" == "saved"$'\n'* ]]
  run "$DT_BIN" help copy
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt paste"* ]]
  run "$DT_BIN" help clipboard
  [ "$status" -eq 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = saved ]
  [ "$(cat "$MOCK_CLIPBOARD")" = saved ]
  run "$DT_BIN" list -t share
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^copy[[:space:]]+c$'
  printf '%s\n' "$output" | grep -E '^paste[[:space:]]+v$'
  printf '%s\n' "$output" | grep -E '^clipboard[[:space:]]+cb$'
}

@test "clipboard aliases support default and named captures, replay and cleanup" {
  run bash -c 'printf default-output | "$DT_BIN" c'
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run bash -c 'printf build-output | "$DT_BIN" c build'
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == "build-output"$'\n'* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = build-output ]
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  [[ "$output" == *build* ]]
  run "$DT_BIN" cb --clear build
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -ne 0 ]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
}

@test "all-project listing labels scopes without changing the system clipboard" {
  capture alpha build
  cd "$TMPDIR/project-b"
  capture beta tests
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
  [[ "$output" == *"project-b"*"tests"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "old unnamed project captures remain visible and receive labels on visit" {
  capture old build
  local label
  label="$(find "$TMPDIR/dt-copy-$UID/projects" -name scope.path -type f)"
  rm "$label"
  cd "$TMPDIR/project-b"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Unknown project ("* ]]
  [[ "$output" == *"build"* ]]
  cd "$TMPDIR/project-a"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
}

@test "legacy unscoped capture is visible in the global catalog" {
  capture current
  printf older > "$TMPDIR/dt-copy-$UID/dt-copy.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Legacy unscoped capture"* ]]
}

@test "global catalog skips symlink captures" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  ln -s "$log" "$(dirname "$log")/unsafe.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" != *"unsafe"* ]]
}

@test "terminal browser selection copies and cleans up without an EXIT trap error" {
  capture selected build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -eq 0 ]
  [ "$output" = selected ]
  [ "$(cat "$MOCK_CLIPBOARD")" = selected ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal browser clipboard failure cleans up and preserves original" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Clipboard copy failed"* ]]
  [[ "$output" != *"unbound variable"* ]]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "terminal menu supports multiple selections, invalid input and explicit quit" {
  capture first build
  capture second tests
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "99\n1\n2\nq\n" | browse_menu'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Invalid selection"* ]]
  [[ "$output" == *first* ]]
  [[ "$output" == *second* ]]
  [ "$(printf '%s\n' "$output" | grep -c 'Copied to clipboard.')" -eq 2 ]
  [ "$(cat "$MOCK_CLIPBOARD")" = second ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal menu continues after clipboard failure and exits on Enter" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "1\n1\n\n" | browse_menu'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'Copy failed. Select another capture')" -eq 2 ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "global catalog shows timestamps and single-line bounded previews without copying" {
  capture 'Hello Hoang' build
  capture '01234567890123456789012345678901234567890123456789' tests
  printf 'line one\nline two\t\033[31m' | "$DT_BIN" copy controls
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"PROJECT"* && "$output" == *"UPDATED (LOCAL)"* && "$output" == *"PREVIEW"* ]]
  [[ "$output" == *"Hello Hoang"* ]]
  [[ "$output" == *"0123456789012345678901234567890123456..."* ]]
  [[ "$output" == *"line one line two ?[31m"* ]]
  [[ "$output" != *$'\033'* ]]
  printf '%s\n' "$output" | grep -E '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "wide terminal previews use all remaining columns" {
  capture '01234567890123456789012345678901234567890123456789' build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 160'
  [ "$status" -eq 0 ]
  [[ "$output" == *"01234567890123456789012345678901234567890123456789"* ]]
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 80'
  [ "$status" -eq 0 ]
  [[ "$output" == *"..."* ]]
  printf '%s\n' "$output" | awk 'length($0)>80 {exit 1}'
}

@test "large captures show last line and exact hidden line count" {
  seq 1 12 > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [[ "$output" == $'1\n2\n3\n4\n5\n'* ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}


  run "$DT_BIN" clipboard build
  [ "$status" -eq 0 ]
  [ "$output" = sample ]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "cleanup removes selected slots only and clear all is project-scoped" {
  capture a
  capture b build
  cd "$TMPDIR/project-b"
  capture protected
  cd "$TMPDIR/project-a"
  "$DT_BIN" clipboard --clear build
  run "$DT_BIN" paste build
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = a ]
  "$DT_BIN" clipboard --clear --all
  run "$DT_BIN" clipboard
  [[ "$output" == *"No saved captures"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = protected ]
  cd "$TMPDIR/project-b"
  run "$DT_BIN" paste
  [[ "$output" == "protected"$'\n'* ]]
}

@test "missing captures and invalid slot paths fail safely" {
  run "$DT_BIN" paste
  [ "$status" -ne 0 ]
  [[ "$output" == *"No saved capture"* ]]
  [ ! -e "$MOCK_CLIPBOARD" ]
  run bash -c 'printf unwanted | "$DT_BIN" copy ../escape'
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard --clear ../escape
  [ "$status" -ne 0 ]
}

@test "clipboard failure preserves saved output" {
  export MOCK_FAIL=1
  run bash -c 'printf retained | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [[ "$output" == *retained* ]]
  run "$DT_BIN" clipboard default
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "symlink cache files are rejected without overwriting their targets" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  rm "$log"
  printf protected > "$TMPDIR/target"
  ln -s "$TMPDIR/target" "$log"
  run bash -c 'printf unwanted | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [ "$(cat "$TMPDIR/target")" = protected ]
}

@test "paste ignores redirected input and explicit help does not modify captures" {
  capture saved
  run bash -c 'printf ignored | "$DT_BIN" paste'
  [ "$status" -eq 0 ]
  [[ "$output" == "saved"$'\n'* ]]
  run "$DT_BIN" help copy
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt paste"* ]]
  run "$DT_BIN" help clipboard
  [ "$status" -eq 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = saved ]
  [ "$(cat "$MOCK_CLIPBOARD")" = saved ]
  run "$DT_BIN" list -t share
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^copy[[:space:]]+c$'
  printf '%s\n' "$output" | grep -E '^paste[[:space:]]+v$'
  printf '%s\n' "$output" | grep -E '^clipboard[[:space:]]+cb$'
}

@test "clipboard aliases support default and named captures, replay and cleanup" {
  run bash -c 'printf default-output | "$DT_BIN" c'
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run bash -c 'printf build-output | "$DT_BIN" c build'
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == "build-output"$'\n'* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = build-output ]
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  [[ "$output" == *build* ]]
  run "$DT_BIN" cb --clear build
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -ne 0 ]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
}

@test "all-project listing labels scopes without changing the system clipboard" {
  capture alpha build
  cd "$TMPDIR/project-b"
  capture beta tests
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
  [[ "$output" == *"project-b"*"tests"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "old unnamed project captures remain visible and receive labels on visit" {
  capture old build
  local label
  label="$(find "$TMPDIR/dt-copy-$UID/projects" -name scope.path -type f)"
  rm "$label"
  cd "$TMPDIR/project-b"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Unknown project ("* ]]
  [[ "$output" == *"build"* ]]
  cd "$TMPDIR/project-a"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
}

@test "legacy unscoped capture is visible in the global catalog" {
  capture current
  printf older > "$TMPDIR/dt-copy-$UID/dt-copy.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Legacy unscoped capture"* ]]
}

@test "global catalog skips symlink captures" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  ln -s "$log" "$(dirname "$log")/unsafe.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" != *"unsafe"* ]]
}

@test "terminal browser selection copies and cleans up without an EXIT trap error" {
  capture selected build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -eq 0 ]
  [ "$output" = selected ]
  [ "$(cat "$MOCK_CLIPBOARD")" = selected ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal browser clipboard failure cleans up and preserves original" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Clipboard copy failed"* ]]
  [[ "$output" != *"unbound variable"* ]]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "terminal menu supports multiple selections, invalid input and explicit quit" {
  capture first build
  capture second tests
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "99\n1\n2\nq\n" | browse_menu'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Invalid selection"* ]]
  [[ "$output" == *first* ]]
  [[ "$output" == *second* ]]
  [ "$(printf '%s\n' "$output" | grep -c 'Copied to clipboard.')" -eq 2 ]
  [ "$(cat "$MOCK_CLIPBOARD")" = second ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal menu continues after clipboard failure and exits on Enter" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "1\n1\n\n" | browse_menu'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'Copy failed. Select another capture')" -eq 2 ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "global catalog shows timestamps and single-line bounded previews without copying" {
  capture 'Hello Hoang' build
  capture '01234567890123456789012345678901234567890123456789' tests
  printf 'line one\nline two\t\033[31m' | "$DT_BIN" copy controls
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"PROJECT"* && "$output" == *"UPDATED (LOCAL)"* && "$output" == *"PREVIEW"* ]]
  [[ "$output" == *"Hello Hoang"* ]]
  [[ "$output" == *"0123456789012345678901234567890123456..."* ]]
  [[ "$output" == *"line one line two ?[31m"* ]]
  [[ "$output" != *$'\033'* ]]
  printf '%s\n' "$output" | grep -E '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "wide terminal previews use all remaining columns" {
  capture '01234567890123456789012345678901234567890123456789' build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 160'
  [ "$status" -eq 0 ]
  [[ "$output" == *"01234567890123456789012345678901234567890123456789"* ]]
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 80'
  [ "$status" -eq 0 ]
  [[ "$output" == *"..."* ]]
  printf '%s\n' "$output" | awk 'length($0)>80 {exit 1}'
}

@test "large captures show last line and exact hidden line count" {
  seq 1 12 > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [[ "$output" == $'1\n2\n3\n4\n5\n'* ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

12\n'* ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}


  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+7  run "$DT_BIN" clipboard build
  [ "$status" -eq 0 ]
  [ "$output" = sample ]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "cleanup removes selected slots only and clear all is project-scoped" {
  capture a
  capture b build
  cd "$TMPDIR/project-b"
  capture protected
  cd "$TMPDIR/project-a"
  "$DT_BIN" clipboard --clear build
  run "$DT_BIN" paste build
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = a ]
  "$DT_BIN" clipboard --clear --all
  run "$DT_BIN" clipboard
  [[ "$output" == *"No saved captures"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = protected ]
  cd "$TMPDIR/project-b"
  run "$DT_BIN" paste
  [[ "$output" == "protected"$'\n'* ]]
}

@test "missing captures and invalid slot paths fail safely" {
  run "$DT_BIN" paste
  [ "$status" -ne 0 ]
  [[ "$output" == *"No saved capture"* ]]
  [ ! -e "$MOCK_CLIPBOARD" ]
  run bash -c 'printf unwanted | "$DT_BIN" copy ../escape'
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard --clear ../escape
  [ "$status" -ne 0 ]
}

@test "clipboard failure preserves saved output" {
  export MOCK_FAIL=1
  run bash -c 'printf retained | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [[ "$output" == *retained* ]]
  run "$DT_BIN" clipboard default
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "symlink cache files are rejected without overwriting their targets" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  rm "$log"
  printf protected > "$TMPDIR/target"
  ln -s "$TMPDIR/target" "$log"
  run bash -c 'printf unwanted | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [ "$(cat "$TMPDIR/target")" = protected ]
}

@test "paste ignores redirected input and explicit help does not modify captures" {
  capture saved
  run bash -c 'printf ignored | "$DT_BIN" paste'
  [ "$status" -eq 0 ]
  [[ "$output" == "saved"$'\n'* ]]
  run "$DT_BIN" help copy
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt paste"* ]]
  run "$DT_BIN" help clipboard
  [ "$status" -eq 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = saved ]
  [ "$(cat "$MOCK_CLIPBOARD")" = saved ]
  run "$DT_BIN" list -t share
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^copy[[:space:]]+c$'
  printf '%s\n' "$output" | grep -E '^paste[[:space:]]+v$'
  printf '%s\n' "$output" | grep -E '^clipboard[[:space:]]+cb$'
}

@test "clipboard aliases support default and named captures, replay and cleanup" {
  run bash -c 'printf default-output | "$DT_BIN" c'
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run bash -c 'printf build-output | "$DT_BIN" c build'
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == "build-output"$'\n'* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = build-output ]
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  [[ "$output" == *build* ]]
  run "$DT_BIN" cb --clear build
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -ne 0 ]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
}

@test "all-project listing labels scopes without changing the system clipboard" {
  capture alpha build
  cd "$TMPDIR/project-b"
  capture beta tests
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
  [[ "$output" == *"project-b"*"tests"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "old unnamed project captures remain visible and receive labels on visit" {
  capture old build
  local label
  label="$(find "$TMPDIR/dt-copy-$UID/projects" -name scope.path -type f)"
  rm "$label"
  cd "$TMPDIR/project-b"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Unknown project ("* ]]
  [[ "$output" == *"build"* ]]
  cd "$TMPDIR/project-a"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
}

@test "legacy unscoped capture is visible in the global catalog" {
  capture current
  printf older > "$TMPDIR/dt-copy-$UID/dt-copy.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Legacy unscoped capture"* ]]
}

@test "global catalog skips symlink captures" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  ln -s "$log" "$(dirname "$log")/unsafe.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" != *"unsafe"* ]]
}

@test "terminal browser selection copies and cleans up without an EXIT trap error" {
  capture selected build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -eq 0 ]
  [ "$output" = selected ]
  [ "$(cat "$MOCK_CLIPBOARD")" = selected ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal browser clipboard failure cleans up and preserves original" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Clipboard copy failed"* ]]
  [[ "$output" != *"unbound variable"* ]]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "terminal menu supports multiple selections, invalid input and explicit quit" {
  capture first build
  capture second tests
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "99\n1\n2\nq\n" | browse_menu'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Invalid selection"* ]]
  [[ "$output" == *first* ]]
  [[ "$output" == *second* ]]
  [ "$(printf '%s\n' "$output" | grep -c 'Copied to clipboard.')" -eq 2 ]
  [ "$(cat "$MOCK_CLIPBOARD")" = second ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal menu continues after clipboard failure and exits on Enter" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "1\n1\n\n" | browse_menu'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'Copy failed. Select another capture')" -eq 2 ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "global catalog shows timestamps and single-line bounded previews without copying" {
  capture 'Hello Hoang' build
  capture '01234567890123456789012345678901234567890123456789' tests
  printf 'line one\nline two\t\033[31m' | "$DT_BIN" copy controls
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"PROJECT"* && "$output" == *"UPDATED (LOCAL)"* && "$output" == *"PREVIEW"* ]]
  [[ "$output" == *"Hello Hoang"* ]]
  [[ "$output" == *"0123456789012345678901234567890123456..."* ]]
  [[ "$output" == *"line one line two ?[31m"* ]]
  [[ "$output" != *$'\033'* ]]
  printf '%s\n' "$output" | grep -E '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "wide terminal previews use all remaining columns" {
  capture '01234567890123456789012345678901234567890123456789' build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 160'
  [ "$status" -eq 0 ]
  [[ "$output" == *"01234567890123456789012345678901234567890123456789"* ]]
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 80'
  [ "$status" -eq 0 ]
  [[ "$output" == *"..."* ]]
  printf '%s\n' "$output" | awk 'length($0)>80 {exit 1}'
}

@test "large captures show last line and exact hidden line count" {
  seq 1 12 > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [[ "$output" == * ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}


  run "$DT_BIN" clipboard build
  [ "$status" -eq 0 ]
  [ "$output" = sample ]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "cleanup removes selected slots only and clear all is project-scoped" {
  capture a
  capture b build
  cd "$TMPDIR/project-b"
  capture protected
  cd "$TMPDIR/project-a"
  "$DT_BIN" clipboard --clear build
  run "$DT_BIN" paste build
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = a ]
  "$DT_BIN" clipboard --clear --all
  run "$DT_BIN" clipboard
  [[ "$output" == *"No saved captures"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = protected ]
  cd "$TMPDIR/project-b"
  run "$DT_BIN" paste
  [[ "$output" == "protected"$'\n'* ]]
}

@test "missing captures and invalid slot paths fail safely" {
  run "$DT_BIN" paste
  [ "$status" -ne 0 ]
  [[ "$output" == *"No saved capture"* ]]
  [ ! -e "$MOCK_CLIPBOARD" ]
  run bash -c 'printf unwanted | "$DT_BIN" copy ../escape'
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard --clear ../escape
  [ "$status" -ne 0 ]
}

@test "clipboard failure preserves saved output" {
  export MOCK_FAIL=1
  run bash -c 'printf retained | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [[ "$output" == *retained* ]]
  run "$DT_BIN" clipboard default
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "symlink cache files are rejected without overwriting their targets" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  rm "$log"
  printf protected > "$TMPDIR/target"
  ln -s "$TMPDIR/target" "$log"
  run bash -c 'printf unwanted | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [ "$(cat "$TMPDIR/target")" = protected ]
}

@test "paste ignores redirected input and explicit help does not modify captures" {
  capture saved
  run bash -c 'printf ignored | "$DT_BIN" paste'
  [ "$status" -eq 0 ]
  [[ "$output" == "saved"$'\n'* ]]
  run "$DT_BIN" help copy
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt paste"* ]]
  run "$DT_BIN" help clipboard
  [ "$status" -eq 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = saved ]
  [ "$(cat "$MOCK_CLIPBOARD")" = saved ]
  run "$DT_BIN" list -t share
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^copy[[:space:]]+c$'
  printf '%s\n' "$output" | grep -E '^paste[[:space:]]+v$'
  printf '%s\n' "$output" | grep -E '^clipboard[[:space:]]+cb$'
}

@test "clipboard aliases support default and named captures, replay and cleanup" {
  run bash -c 'printf default-output | "$DT_BIN" c'
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run bash -c 'printf build-output | "$DT_BIN" c build'
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == "build-output"$'\n'* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = build-output ]
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  [[ "$output" == *build* ]]
  run "$DT_BIN" cb --clear build
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -ne 0 ]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
}

@test "all-project listing labels scopes without changing the system clipboard" {
  capture alpha build
  cd "$TMPDIR/project-b"
  capture beta tests
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
  [[ "$output" == *"project-b"*"tests"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "old unnamed project captures remain visible and receive labels on visit" {
  capture old build
  local label
  label="$(find "$TMPDIR/dt-copy-$UID/projects" -name scope.path -type f)"
  rm "$label"
  cd "$TMPDIR/project-b"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Unknown project ("* ]]
  [[ "$output" == *"build"* ]]
  cd "$TMPDIR/project-a"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
}

@test "legacy unscoped capture is visible in the global catalog" {
  capture current
  printf older > "$TMPDIR/dt-copy-$UID/dt-copy.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Legacy unscoped capture"* ]]
}

@test "global catalog skips symlink captures" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  ln -s "$log" "$(dirname "$log")/unsafe.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" != *"unsafe"* ]]
}

@test "terminal browser selection copies and cleans up without an EXIT trap error" {
  capture selected build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -eq 0 ]
  [ "$output" = selected ]
  [ "$(cat "$MOCK_CLIPBOARD")" = selected ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal browser clipboard failure cleans up and preserves original" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Clipboard copy failed"* ]]
  [[ "$output" != *"unbound variable"* ]]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "terminal menu supports multiple selections, invalid input and explicit quit" {
  capture first build
  capture second tests
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "99\n1\n2\nq\n" | browse_menu'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Invalid selection"* ]]
  [[ "$output" == *first* ]]
  [[ "$output" == *second* ]]
  [ "$(printf '%s\n' "$output" | grep -c 'Copied to clipboard.')" -eq 2 ]
  [ "$(cat "$MOCK_CLIPBOARD")" = second ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal menu continues after clipboard failure and exits on Enter" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "1\n1\n\n" | browse_menu'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'Copy failed. Select another capture')" -eq 2 ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "global catalog shows timestamps and single-line bounded previews without copying" {
  capture 'Hello Hoang' build
  capture '01234567890123456789012345678901234567890123456789' tests
  printf 'line one\nline two\t\033[31m' | "$DT_BIN" copy controls
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"PROJECT"* && "$output" == *"UPDATED (LOCAL)"* && "$output" == *"PREVIEW"* ]]
  [[ "$output" == *"Hello Hoang"* ]]
  [[ "$output" == *"0123456789012345678901234567890123456..."* ]]
  [[ "$output" == *"line one line two ?[31m"* ]]
  [[ "$output" != *$'\033'* ]]
  printf '%s\n' "$output" | grep -E '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "wide terminal previews use all remaining columns" {
  capture '01234567890123456789012345678901234567890123456789' build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 160'
  [ "$status" -eq 0 ]
  [[ "$output" == *"01234567890123456789012345678901234567890123456789"* ]]
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 80'
  [ "$status" -eq 0 ]
  [[ "$output" == *"..."* ]]
  printf '%s\n' "$output" | awk 'length($0)>80 {exit 1}'
}

@test "large captures show last line and exact hidden line count" {
  seq 1 12 > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [[ "$output" == $'1\n2\n3\n4\n5\n'* ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

12\n'* ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}


  run "$DT_BIN" clipboard build
  [ "$status" -eq 0 ]
  [ "$output" = sample ]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "cleanup removes selected slots only and clear all is project-scoped" {
  capture a
  capture b build
  cd "$TMPDIR/project-b"
  capture protected
  cd "$TMPDIR/project-a"
  "$DT_BIN" clipboard --clear build
  run "$DT_BIN" paste build
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = a ]
  "$DT_BIN" clipboard --clear --all
  run "$DT_BIN" clipboard
  [[ "$output" == *"No saved captures"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = protected ]
  cd "$TMPDIR/project-b"
  run "$DT_BIN" paste
  [[ "$output" == "protected"$'\n'* ]]
}

@test "missing captures and invalid slot paths fail safely" {
  run "$DT_BIN" paste
  [ "$status" -ne 0 ]
  [[ "$output" == *"No saved capture"* ]]
  [ ! -e "$MOCK_CLIPBOARD" ]
  run bash -c 'printf unwanted | "$DT_BIN" copy ../escape'
  [ "$status" -ne 0 ]
  run "$DT_BIN" clipboard --clear ../escape
  [ "$status" -ne 0 ]
}

@test "clipboard failure preserves saved output" {
  export MOCK_FAIL=1
  run bash -c 'printf retained | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [[ "$output" == *retained* ]]
  run "$DT_BIN" clipboard default
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "symlink cache files are rejected without overwriting their targets" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  rm "$log"
  printf protected > "$TMPDIR/target"
  ln -s "$TMPDIR/target" "$log"
  run bash -c 'printf unwanted | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [ "$(cat "$TMPDIR/target")" = protected ]
}

@test "paste ignores redirected input and explicit help does not modify captures" {
  capture saved
  run bash -c 'printf ignored | "$DT_BIN" paste'
  [ "$status" -eq 0 ]
  [[ "$output" == "saved"$'\n'* ]]
  run "$DT_BIN" help copy
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt paste"* ]]
  run "$DT_BIN" help clipboard
  [ "$status" -eq 0 ]
  run "$DT_BIN" clipboard default
  [ "$output" = saved ]
  [ "$(cat "$MOCK_CLIPBOARD")" = saved ]
  run "$DT_BIN" list -t share
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^copy[[:space:]]+c$'
  printf '%s\n' "$output" | grep -E '^paste[[:space:]]+v$'
  printf '%s\n' "$output" | grep -E '^clipboard[[:space:]]+cb$'
}

@test "clipboard aliases support default and named captures, replay and cleanup" {
  run bash -c 'printf default-output | "$DT_BIN" c'
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
  run bash -c 'printf build-output | "$DT_BIN" c build'
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == "build-output"$'\n'* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = build-output ]
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  [[ "$output" == *build* ]]
  run "$DT_BIN" cb --clear build
  [ "$status" -eq 0 ]
  run "$DT_BIN" v build
  [ "$status" -ne 0 ]
  run "$DT_BIN" v
  [ "$status" -eq 0 ]
  [[ "$output" == "default-output"$'\n'* ]]
}

@test "all-project listing labels scopes without changing the system clipboard" {
  capture alpha build
  cd "$TMPDIR/project-b"
  capture beta tests
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
  [[ "$output" == *"project-b"*"tests"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "old unnamed project captures remain visible and receive labels on visit" {
  capture old build
  local label
  label="$(find "$TMPDIR/dt-copy-$UID/projects" -name scope.path -type f)"
  rm "$label"
  cd "$TMPDIR/project-b"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Unknown project ("* ]]
  [[ "$output" == *"build"* ]]
  cd "$TMPDIR/project-a"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"project-a"*"build"* ]]
}

@test "legacy unscoped capture is visible in the global catalog" {
  capture current
  printf older > "$TMPDIR/dt-copy-$UID/dt-copy.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"Legacy unscoped capture"* ]]
}

@test "global catalog skips symlink captures" {
  capture safe
  local log
  log="$(find "$TMPDIR/dt-copy-$UID/projects" -name default.log -type f)"
  ln -s "$log" "$(dirname "$log")/unsafe.log"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" != *"unsafe"* ]]
}

@test "terminal browser selection copies and cleans up without an EXIT trap error" {
  capture selected build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -eq 0 ]
  [ "$output" = selected ]
  [ "$(cat "$MOCK_CLIPBOARD")" = selected ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal browser clipboard failure cleans up and preserves original" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache build; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; copy_selected_capture "$log"'
  [ "$status" -ne 0 ]
  [[ "$output" == *"Clipboard copy failed"* ]]
  [[ "$output" != *"unbound variable"* ]]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = retained ]
}

@test "terminal menu supports multiple selections, invalid input and explicit quit" {
  capture first build
  capture second tests
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "99\n1\n2\nq\n" | browse_menu'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Invalid selection"* ]]
  [[ "$output" == *first* ]]
  [[ "$output" == *second* ]]
  [ "$(printf '%s\n' "$output" | grep -c 'Copied to clipboard.')" -eq 2 ]
  [ "$(cat "$MOCK_CLIPBOARD")" = second ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "terminal menu continues after clipboard failure and exits on Enter" {
  capture retained build
  export MOCK_FAIL=1
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; printf "1\n1\n\n" | browse_menu'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'Copy failed. Select another capture')" -eq 2 ]
  [ -z "$(find "$TMPDIR/dt-copy-$UID" -name '.browse.*' -print)" ]
}

@test "global catalog shows timestamps and single-line bounded previews without copying" {
  capture 'Hello Hoang' build
  capture '01234567890123456789012345678901234567890123456789' tests
  printf 'line one\nline two\t\033[31m' | "$DT_BIN" copy controls
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"PROJECT"* && "$output" == *"UPDATED (LOCAL)"* && "$output" == *"PREVIEW"* ]]
  [[ "$output" == *"Hello Hoang"* ]]
  [[ "$output" == *"0123456789012345678901234567890123456..."* ]]
  [[ "$output" == *"line one line two ?[31m"* ]]
  [[ "$output" != *$'\033'* ]]
  printf '%s\n' "$output" | grep -E '[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

@test "wide terminal previews use all remaining columns" {
  capture '01234567890123456789012345678901234567890123456789' build
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 160'
  [ "$status" -eq 0 ]
  [[ "$output" == *"01234567890123456789012345678901234567890123456789"* ]]
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/browser.bash"; collect_captures; show_captures 80'
  [ "$status" -eq 0 ]
  [[ "$output" == *"..."* ]]
  printf '%s\n' "$output" | awk 'length($0)>80 {exit 1}'
}

@test "large captures show last line and exact hidden line count" {
  seq 1 12 > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [[ "$output" == * ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

12\n'* ]]
  [[ "$output" == *"11 hidden"* ]]
  [[ "$output" == *"12 total lines"* ]]
  [[ "$output" == *"Copied to clipboard"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  "$DT_BIN" cb build > "$TMPDIR/saved"
  cmp "$TMPDIR/input" "$TMPDIR/saved"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [[ "$output" == *"11 hidden"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "long single line preview is capped without altering copied bytes" {
  awk 'BEGIN {for (i=0; i<1000; i++) printf "x"}' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1 | wc -c | tr -d '[:space:]')" -eq 201 ]
  [[ "$output" == *"preview clipped"* ]]
  [[ "$output" == *"1 total line"* ]]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "empty input and clipboard failure report accurately" {
  run bash -c '"$DT_BIN" c < /dev/null'
  [ "$status" -eq 0 ]
  [[ "$output" == *"(empty capture)"* ]]
  [[ "$output" == *"0 total lines"* ]]
  export MOCK_FAIL=1
  run bash -c 'printf failure | "$DT_BIN" c build'
  [ "$status" -ne 0 ]
  [[ "$output" != *"Copied to clipboard"* ]]
  run "$DT_BIN" cb build
  [ "$status" -eq 0 ]
  [ "$output" = failure ]
}

@test "project catalog counts logical lines and bytes including empty captures" {
  printf 'one\ntwo\nlast' | "$DT_BIN" c build
  "$DT_BIN" c empty < /dev/null
  printf 'one\n' | "$DT_BIN" c default
  printf external > "$MOCK_CLIPBOARD"
  run "$DT_BIN" cb
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^SLOT[[:space:]]+LINES[[:space:]]+BYTES$'
  printf '%s\n' "$output" | grep -E '^build[[:space:]]+3[[:space:]]+12$'
  printf '%s\n' "$output" | grep -E '^default[[:space:]]+1[[:space:]]+4$'
  printf '%s\n' "$output" | grep -E '^empty[[:space:]]+0[[:space:]]+0$'
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}


@test "last nonblank line is displayed and all status details share one line" {
  printf 'start\nend\n\n' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" c build < "$TMPDIR/input"'
  [ "$status" -eq 0 ]
  [[ "$output" == $'end\n'* ]]
  [[ "$output" == *"Copied to clipboard"*"3 total lines"*"2 hidden"* ]]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d '[:space:]')" -eq 2 ]
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
  run "$DT_BIN" v build
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d '[:space:]')" -eq 2 ]
}
