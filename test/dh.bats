#!/usr/bin/env bats
# Change History: 2026-12-04 — Cover Device Helper routing, status and shell lifecycle.
load "support/test_helpers.bash"

setup() {
  export HOME="$(make_temp_home)"
  export SHELL=/bin/bash
  mkdir -p "$HOME/mock/tools"
  cp "$(dirname "$(dt_bin)")/tools/dh" "$HOME/mock/tools/dh"
  cat > "$HOME/mock/dt" <<'EOF'
#!/usr/bin/env bash
printf '<%s>\n' "$@"
if [[ "${1:-}" == tb && "${2:-}" == off ]]; then exit 7; fi
EOF
  chmod +x "$HOME/mock/dt" "$HOME/mock/tools/dh"
}

teardown() { rm -rf "$HOME"; }

@test "dh is discoverable and has help" {
  run "$(dt_bin)" dh help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Device Helper"* ]]
  [[ "$output" == *"dh locale"* ]]
}

@test "dh routes tools and preserves arguments and exit codes" {
  run "$HOME/mock/tools/dh" dm on
  [ "$status" -eq 0 ]
  [ "$output" = $'<dm>\n<on>' ]
  run "$HOME/mock/tools/dh" lang fr --source "my app"
  [ "$status" -eq 0 ]
  [ "$output" = $'<alang>\n<fr>\n<--source>\n<my app>' ]
  run "$HOME/mock/tools/dh" locale en_GB
  [ "$output" = $'<aloc>\n<en_GB>' ]
  run "$HOME/mock/tools/dh" tb off
  [ "$status" -eq 7 ]
}

@test "dh distinguishes device selection from language selection" {
  run "$HOME/mock/tools/dh" switch dm android:PIXEL
  [ "$output" = $'<dm>\n<switch>\n<android:PIXEL>' ]
  run "$HOME/mock/tools/dh" switch lang --device SIM
  [ "$output" = $'<alang>\n<config>\n<--device>\n<SIM>' ]
  run "$HOME/mock/tools/dh" lang switch
  [ "$output" = $'<alang>\n<switch>' ]
  run "$HOME/mock/tools/dh" help locale
  [ "$output" = $'<help>\n<aloc>' ]
}

@test "dh status shows saved targets without device discovery" {
  mkdir -p "$HOME/.dt/dm"
  printf 'android:PIXEL\n' > "$HOME/.dt/dm/device"
  run "$HOME/mock/tools/dh" status
  [ "$status" -eq 0 ]
  [[ "$output" == *"dm: android:PIXEL"* ]]
  [[ "$output" == *"tb: not configured"* ]]
  [[ "$output" == *"<alang>"* ]]
  [ ! -e "$HOME/.dt/tb" ]
}

@test "dh rejects unknown commands and installs only its own shortcut" {
  run "$HOME/mock/tools/dh" unknown
  [ "$status" -eq 2 ]
  run "$(dt_bin)" dh install --yes
  [ "$status" -eq 0 ]
  grep -F 'command dt dh "$@"' "$HOME/.bashrc"
  run "$(dt_bin)" dh uninstall --yes
  [ "$status" -eq 0 ]
  ! grep -F '# dt:dh start' "$HOME/.bashrc"
}

@test "dh forwards font scale and show taps routes" {
  run "$HOME/mock/tools/dh" fs 2.0
  [ "$status" -eq 0 ]
  [ "$output" = $'<fs>\n<2.0>' ]
  run "$HOME/mock/tools/dh" st on
  [ "$status" -eq 0 ]
  [ "$output" = $'<st>\n<on>' ]
}
