#!/usr/bin/env bats
# Change History: 2026-12-12 — Assert saved output is displayed on replay.
# Change History: 2026-12-12 — Capture/replay, replacement, help and clipboard failure tests.
load "support/test_helpers.bash"

setup() {
  export TMPDIR="$BATS_TEST_TMPDIR"
  export MOCK_CLIPBOARD="$TMPDIR/clipboard"
  mkdir -p "$TMPDIR/bin"
  export PATH="$TMPDIR/bin:$PATH"
  cat > "$TMPDIR/bin/pbcopy" <<'EOF'
#!/usr/bin/env bash
if [[ "${MOCK_FAIL:-0}" == 1 ]]; then exit 1; fi
cat > "$MOCK_CLIPBOARD"
EOF
  chmod +x "$TMPDIR/bin/pbcopy"
  export DT_BIN="$(dt_bin)"
  export COPY_LOG="$TMPDIR/dt-copy-$UID/dt-copy.log"
}

@test "copy streams, saves, copies and preserves exact bytes" {
  printf 'one\ntwo\nno trailing newline' > "$TMPDIR/input"
  run bash -c '"$DT_BIN" copy < "$TMPDIR/input" > "$TMPDIR/output"'
  [ "$status" -eq 0 ]
  cmp "$TMPDIR/input" "$TMPDIR/output"
  cmp "$TMPDIR/input" "$COPY_LOG"
  cmp "$TMPDIR/input" "$MOCK_CLIPBOARD"
}

@test "new capture replaces prior capture and explicit replay restores clipboard" {
  run bash -c 'printf old | "$DT_BIN" copy; printf new | "$DT_BIN" copy'
  [ "$status" -eq 0 ]
  printf overwritten > "$MOCK_CLIPBOARD"
  run "$DT_BIN" copy --last
  [ "$status" -eq 0 ]
  [ "$output" = new ]
  [ "$(cat "$COPY_LOG")" = new ]
  cmp "$COPY_LOG" "$MOCK_CLIPBOARD"
}

@test "replay without capture fails without creating a clipboard" {
  run "$DT_BIN" copy --last
  [ "$status" -ne 0 ]
  [[ "$output" == *"No saved capture"* ]]
  [ ! -e "$MOCK_CLIPBOARD" ]
}

@test "clipboard failure keeps saved and displayed output" {
  export MOCK_FAIL=1
  run bash -c 'printf retained | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [[ "$output" == *retained* ]]
  [ "$(cat "$COPY_LOG")" = retained ]
}

@test "copy rejects symlink cache files without overwriting their targets" {
  mkdir -m 700 "$(dirname "$COPY_LOG")"
  printf protected > "$TMPDIR/target"
  ln -s "$TMPDIR/target" "$COPY_LOG"
  run bash -c 'printf unwanted | "$DT_BIN" copy'
  [ "$status" -ne 0 ]
  [ "$(cat "$TMPDIR/target")" = protected ]
}

@test "copy is discoverable and explicit help does not read stdin" {
  run "$DT_BIN" help copy
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt copy --last"* ]]
  run "$DT_BIN" list -t share
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -E '^copy$'
}
