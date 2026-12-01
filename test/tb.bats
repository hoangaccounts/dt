#!/usr/bin/env bats
# Change History: 2026-12-01 — Cover TalkBack, device selection, and safe failures.
# 2026-12-01 — Cover shell shortcut lifecycle and conflicts.
# 2026-12-01 — Rename device selection command to switch.
load "support/test_helpers.bash"

setup() {
  export HOME="$(make_temp_home)"
  mkdir -p "$HOME/bin"
  export PATH="$HOME/bin:$PATH"
  export GOOGLE_TB=com.google.android.marvin.talkback/.TalkBackService
  export SAMSUNG_TB=com.samsung.android.accessibility.talkback/com.samsung.android.marvin.talkback.TalkBackService
  export OTHER=com.example/.OtherService
  printf 'List of devices attached\nPIXEL device model:Pixel\n' > "$HOME/devices"
  printf '%s\n' "$GOOGLE_TB" > "$HOME/installed"
  printf '%s' "$OTHER" > "$HOME/services"
  cat > "$HOME/bin/adb" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ "$*" == "devices -l" ]]; then
  cat "$HOME/devices"
  exit
fi
[[ "$1" == "-s" && "$3" == "shell" ]] || exit 1
printf '%s\n' "$2" >> "$HOME/targets"
# Simulate ADB's remote shell splitting/quoting.
eval "set -- $4"
case "$*" in
  "am get-current-user") echo 10 ;;
  "cmd package query-services --user 10 --components -a android.accessibilityservice.AccessibilityService") cat "$HOME/installed" ;;
  "settings --user 10 get secure enabled_accessibility_services") cat "$HOME/services" ;;
  "settings --user 10 put secure enabled_accessibility_services "*)
    [[ "$#" == 7 ]]
    printf '%s' "$7" > "$HOME/services"
    printf 'write\n' >> "$HOME/writes" ;;
  *) exit 1 ;;
esac
EOF
  chmod +x "$HOME/bin/adb"
}

teardown() { rm -rf "$HOME"; }

@test "tb help is discoverable and does not use adb" {
  run "$(dt_bin)" tb
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt tb on"* ]]
  [ ! -e "$HOME/targets" ]
}

@test "tb on and off preserve other services and are idempotent" {
  run "$(dt_bin)" tb on
  [ "$status" -eq 0 ]
  [[ "$output" == *"TalkBack ON | PIXEL | user 10"* ]]
  [[ "$(cat "$HOME/services")" == "$OTHER:"*TalkBackService ]]
  run "$(dt_bin)" tb on
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$HOME/writes" | tr -d ' ')" -eq 1 ]
  run "$(dt_bin)" tb off
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/services")" = "$OTHER" ]
  run "$(dt_bin)" tb status
  [ "$status" -eq 0 ]
  [[ "$output" == *"TalkBack OFF"* ]]
}

@test "Samsung TalkBack discovered and disabling last service writes empty value" {
  printf '%s\n' "$SAMSUNG_TB" > "$HOME/installed"
  printf 'null' > "$HOME/services"
  run "$(dt_bin)" tb on
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/services")" = "$SAMSUNG_TB" ]
  run "$(dt_bin)" tb off
  [ "$status" -eq 0 ]
  [ ! -s "$HOME/services" ]
}

@test "multiple devices prompt once, remember choice and allow switching" {
  printf 'SAMSUNG device model:Samsung\nOFFLINE offline\n' >> "$HOME/devices"
  run bash -c 'printf "2\n" | "$1" tb status' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Choose Android device"* ]]
  [ "$(cat "$HOME/.dt/tb/device")" = SAMSUNG ]
  run "$(dt_bin)" tb status
  [ "$status" -eq 0 ]
  [[ "$output" != *"Choose Android device"* ]]
  [[ "$output" == *"SAMSUNG"* ]]
  run "$(dt_bin)" tb switch PIXEL
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/.dt/tb/device")" = PIXEL ]
}

@test "unavailable devices or missing service fail without writing settings" {
  : > "$HOME/installed"
  run "$(dt_bin)" tb on
  [ "$status" -ne 0 ]
  [ ! -e "$HOME/writes" ]
  printf 'List of devices attached\nPIXEL unauthorized\n' > "$HOME/devices"
  run "$(dt_bin)" tb off
  [ "$status" -ne 0 ]
  [[ "$output" == *"No authorized Android devices"* ]]
}

@test "disconnected remembered device requires selection when several remain" {
  mkdir -p "$HOME/.dt/tb"
  printf 'OLD\n' > "$HOME/.dt/tb/device"
  printf 'SAMSUNG device model:Samsung\n' >> "$HOME/devices"
  run bash -c 'printf "1\n" | "$1" tb status' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Choose Android device"* ]]
  [ "$(cat "$HOME/.dt/tb/device")" = PIXEL ]
}


@test "tb installs direct shortcut idempotently and preserves selected device" {
  export SHELL=/bin/bash
  export PATH="$(repo_root):$PATH"
  printf '# user configuration\n' > "$HOME/.bashrc"
  run "$(dt_bin)" tb install --yes
  [ "$status" -eq 0 ]
  run "$(dt_bin)" tb install --yes
  [ "$status" -eq 0 ]
  [ "$(grep -c '^# dt:tb start$' "$HOME/.bashrc")" -eq 1 ]
  run bash --noprofile --norc -c 'source "$HOME/.bashrc"; tb on; tb status; tb off; tb uninstall --yes'
  [ "$status" -eq 0 ]
  [[ "$output" == *"TalkBack ON"* ]]
  [[ "$output" == *"TalkBack OFF"* ]]
  [ "$(cat "$HOME/.bashrc")" = '# user configuration' ]
  [ "$(cat "$HOME/.dt/tb/device")" = PIXEL ]
}

@test "tb install refuses user alias and dry-run does not edit rc" {
  export SHELL=/bin/zsh
  run "$(dt_bin)" tb install --dry-run
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.zshrc" ]
  printf "alias tb='echo custom'\n" > "$HOME/.zshrc"
  run "$(dt_bin)" tb install --yes
  [ "$status" -ne 0 ]
  [ "$(cat "$HOME/.zshrc")" = "alias tb='echo custom'" ]
}

@test "tb rejects removed device subcommand" {
  run "$(dt_bin)" tb device PIXEL
  [ "$status" -ne 0 ]
  [ ! -e "$HOME/targets" ]
}
