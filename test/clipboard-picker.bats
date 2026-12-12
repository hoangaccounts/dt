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
  [[ "$output" == *"1. newer [clipboard]"*"2. older"* ]]
  [[ "$output" == *"   newer"* ]]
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
