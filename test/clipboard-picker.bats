#!/usr/bin/env bats
# Change History: 2026-12-12 — Verify picker ordering, clipboard matching, exact copy, and cancel using the dumb-terminal fallback.
load "support/test_helpers.bash"
setup() {
  export TMPDIR="$BATS_TEST_TMPDIR" MOCK_CLIPBOARD="$BATS_TEST_TMPDIR/clipboard"
  mkdir -p "$TMPDIR/bin" "$TMPDIR/project"
  export PATH="$TMPDIR/bin:$PATH"
  printf '#!/bin/sh\ncat > "$MOCK_CLIPBOARD"\n' > "$TMPDIR/bin/pbcopy"
  printf '#!/bin/sh\ncat "$MOCK_CLIPBOARD"\n' > "$TMPDIR/bin/pbpaste"
  chmod +x "$TMPDIR/bin/pbcopy" "$TMPDIR/bin/pbpaste"
  export DT_BIN="$(dt_bin)"
  cd "$TMPDIR/project"
  printf 'first\nolder' | "$DT_BIN" c older
  printf 'second\nnewer' | "$DT_BIN" c newer
  bash -c 'source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache older; touch -t 202001010000 "$log"; init_cache newer; touch -t 202101010000 "$log"'
}
@test "picker sorts newest first, marks clipboard, copies full contents" {
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/picker.bash"; TERM=dumb project_picker <<< 2'
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^\*1[[:space:]]+newer[[:space:]]+2[[:space:]]'
  printf '%s\n' "$output" | grep -E '^[[:space:]]*2[[:space:]]+older[[:space:]]+2[[:space:]]'
  [[ "$output" == *"COMMAND"*"OUTPUT"* ]]
  [[ "$output" == *"Copied to clipboard: older"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = $'first\nolder' ]
}
@test "external clipboard is not marked and cancel does not change it" {
  printf external > "$MOCK_CLIPBOARD"
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/picker.bash"; TERM=dumb project_picker <<< ""'
  [ "$status" -eq 0 ]
  [[ "$output" != *"*1"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = external ]
}

# Change History: 2026-12-12 — Exercise bounded command and three-line output previews.
@test "command preview flattens multiline command and truncates without mutating source" {
  run bash -c 'source "$(dirname "$DT_BIN")/tools/copy.d/command.bash"; capture_command_read() { printf "git status\nand more arguments"; }; capture_command_preview ignored 14'
  [ "$status" -eq 0 ]
  [ "$output" = 'git status ...' ]
}
@test "output preview retains last three nonblank lines" {
  printf 'discard\none\n\n two\nthree\n' > "$TMPDIR/preview"
  run bash -c 'source "$(dirname "$DT_BIN")/tools/copy.d/command.bash"; capture_output_preview "$TMPDIR/preview" 80'
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'one\n two\nthree')" ]
}

# Change History: 2026-12-12 — Verify total counts for empty, blank and unterminated output.
@test "picker shows total logical lines rather than just preview length" {
  "$DT_BIN" c empty < /dev/null
  printf 'only' | "$DT_BIN" c single
  printf 'one\n\nthree\nfour\nfive' | "$DT_BIN" c many
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/picker.bash"; TERM=dumb project_picker <<< ""'
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E 'empty[[:space:]]+0[[:space:]]'
  printf '%s\n' "$output" | grep -E 'single[[:space:]]+1[[:space:]]'
  printf '%s\n' "$output" | grep -E 'many[[:space:]]+5[[:space:]]'
}

# Change History: 2026-12-12 — Verify compact rows and safe detail wrapping.
@test "compact rows fit terminal and include aligned columns" {
  run bash -c 'source "$(dirname "$DT_BIN")/tools/copy.d/picker.bash"; cols=80; mode=all; reset=""; picker_widths 12 123; picker_row 1 project slot 123 "very long command with arguments and more" "very long output with more text" "" ""'
  [ "$status" -eq 0 ]
  [[ "$output" == *project*slot*123* ]]
  [ "${#output}" -le 79 ]
}
@test "detail wraps long lines and preserves blank lines" {
  printf 'abcdef\n\nxyz' > "$TMPDIR/detail"
  run bash -c 'source "$(dirname "$DT_BIN")/tools/copy.d/picker.bash"; picker_detail_rows "$TMPDIR/detail" 3'
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf "abc\ndef\n\nxyz")" ]
}

# Change History: 2026-12-12 — Verify preview arrow keys page forward and backward without changing clipboard.
@test "detail arrow keys scroll by a full page" {
  seq 1 40 > "$TMPDIR/detail"
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/picker.bash"; cols=80; rows=10; printf "\033[B\033[B\033[A\033[D" | picker_detail "$TMPDIR/detail" sample 40 "$scope" project'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Rows 1-7 /"*"Rows 8-14 /"*"Rows 15-21 /"*"Rows 8-14 /"* ]]
}

# Change History: 2026-12-12 — Verify page counters for complete and partial pages and compact footer widths.
@test "detail position shows current page and total pages alongside rows" {
  run bash -c 'source "$(dirname "$DT_BIN")/tools/copy.d/picker.bash"; picker_detail_position 8 14 23 7 80'
  [ "$status" -eq 0 ]
  [ "$output" = "Page 2 of 4 | Rows 8-14 / 23" ]
  run bash -c 'source "$(dirname "$DT_BIN")/tools/copy.d/picker.bash"; picker_detail_position 22 23 23 7 80'
  [ "$status" -eq 0 ]
  [ "$output" = "Page 4 of 4 | Rows 22-23 / 23" ]
  run bash -c 'source "$(dirname "$DT_BIN")/tools/copy.d/picker.bash"; picker_detail_position 8 14 23 7 24'
  [ "$status" -eq 0 ]
  [ "$output" = "Pg 2/4 | Rows 8-14/23" ]
}
