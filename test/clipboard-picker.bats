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
  [[ "$output" == *"1. newer [clipboard] - 2 lines"*"2. older - 2 lines"* ]]
  [[ "$output" == *"Command: (command unavailable)"*"Output:"*"     newer"* ]]
  [[ "$output" == *"Copied to clipboard: older"* ]]
  [ "$(cat "$MOCK_CLIPBOARD")" = $'first\nolder' ]
}
@test "external clipboard is not marked and cancel does not change it" {
  printf external > "$MOCK_CLIPBOARD"
  run bash -c 'set -euo pipefail; source "$(dirname "$DT_BIN")/tools/copy.d/cache.bash"; init_cache default; source "$(dirname "$DT_BIN")/tools/copy.d/picker.bash"; TERM=dumb project_picker <<< ""'
  [ "$status" -eq 0 ]
  [[ "$output" != *"[clipboard]"* ]]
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
  [[ "$output" == *"empty - 0 lines"* ]]
  [[ "$output" == *"single - 1 line"* ]]
  [[ "$output" == *"many [clipboard] - 5 lines"* ]]
}

# Change History: 2026-12-12 — Verify explicit preview labels and width limits.
@test "preview labels separate command from output without wrapping" {
  run bash -c 'source "$(dirname "$DT_BIN")/tools/copy.d/picker.bash"; picker_render_preview "git status" "$(printf "one\ntwo\nthree")" 24 "" "" ""'
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf "   Command: git status\n   Output:\n     one\n     two\n     three")" ]
  run bash -c 'source "$(dirname "$DT_BIN")/tools/copy.d/picker.bash"; picker_render_preview "long command here" "long output here" 12 "" "" ""'
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | awk 'length($0)>11 {exit 1}'
}
