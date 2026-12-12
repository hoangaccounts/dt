#!/usr/bin/env bats
# Change History: 2026-12-12 — Test GUI launcher source resolution and cache with mocked Swift tools.
load "support/test_helpers.bash"

setup() {
  export MOCK_DIR="$BATS_TEST_TMPDIR"
  export LAUNCHER="$(repo_root)/tools/copy.d/gui-launch.bash"
  export CACHE_HELPER="$(repo_root)/tools/copy.d/cache.bash"
  export SOURCE_FILE="$MOCK_DIR/clipboard-gui.swift"
  export PATH="$MOCK_DIR/bin:$PATH"
  mkdir -p "$MOCK_DIR/bin" "$MOCK_DIR/elsewhere" "$MOCK_DIR/cache"
  printf '// test source\n' > "$SOURCE_FILE"
  cat > "$MOCK_DIR/bin/xcrun" <<'EOF'
#!/usr/bin/env bash
printf '/mock/sdk\n'
EOF
  cat > "$MOCK_DIR/bin/swiftc" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == --version ]]; then
  printf 'mock Swift driver\n' >&2
  printf 'mock Swift compiler\n'
  exit 0
fi
printf 'compile\n' >> "$MOCK_DIR/compiles"
if [[ "${FAIL_COMPILE:-0}" == 1 ]]; then exit 1; fi
while [[ "$#" -gt 0 ]]; do
  case "$1" in
    -o)
      shift
      printf '#!/usr/bin/env bash\nprintf "launched: %%s\\n" "$1"\n' > "$1"
      exit 0 ;;
  esac
  shift
done
exit 2
EOF
  chmod +x "$MOCK_DIR/bin/"*
  cd "$MOCK_DIR/elsewhere"
}

launch() {
  bash -c 'set -euo pipefail; umask 077; root="$MOCK_DIR/cache"; source "$CACHE_HELPER"; source "$LAUNCHER"; launch_clipboard_gui "$SOURCE_FILE"'
}

@test "GUI compiles from an unrelated directory and reuses the native binary" {
  run launch
  [ "$status" -eq 0 ]
  [[ "$output" == "launched: $MOCK_DIR/cache" ]]
  run launch
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$MOCK_DIR/compiles" | tr -d '[:space:]')" -eq 1 ]
  printf '// changed\n' >> "$SOURCE_FILE"
  run launch
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$MOCK_DIR/compiles" | tr -d '[:space:]')" -eq 2 ]
}

@test "missing source fails before compiling" {
  rm "$SOURCE_FILE"
  run launch
  [ "$status" -ne 0 ]
  [[ "$output" == *"GUI source missing"* ]]
  [ ! -e "$MOCK_DIR/compiles" ]
}

@test "failed compilation leaves no staged or cached binary" {
  export FAIL_COMPILE=1
  run launch
  [ "$status" -ne 0 ]
  [[ "$output" == *"GUI compilation failed"* ]]
  [ -z "$(find "$MOCK_DIR/cache/gui" -mindepth 1 -print)" ]
}
