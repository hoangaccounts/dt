#!/usr/bin/env bats
# Change History: 2026-12-01 — Test Android/iOS dark mode, switching and shortcuts.
load "support/test_helpers.bash"

setup() {
  export HOME="$(make_temp_home)"
  mkdir -p "$HOME/bin"
  export PATH="$HOME/bin:$PATH"
  printf 'List of devices attached\nPIXEL device model:Pixel\n' > "$HOME/devices"
  printf 'no' > "$HOME/android-mode"
  printf 'light' > "$HOME/ios-mode"
  printf '{"devices":{}}' > "$HOME/sims"
  cat > "$HOME/bin/adb" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ "$*" == "devices -l" ]]; then cat "$HOME/devices"; exit; fi
[[ "$1" == "-s" && "$2" == "PIXEL" && "$3" == "shell" ]] || exit 1
case "$4" in
  "cmd uimode night") echo "Night mode: $(cat "$HOME/android-mode")" ;;
  "cmd uimode night yes") [[ ! -e "$HOME/refuse" ]] && printf yes > "$HOME/android-mode" || true ;;
  "cmd uimode night no") printf no > "$HOME/android-mode" ;;
  *) exit 1 ;;
esac
EOF
  cat > "$HOME/bin/xcrun" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case "$*" in
  "simctl list devices booted -j") cat "$HOME/sims" ;;
  "simctl ui SIM-123 appearance") cat "$HOME/ios-mode" ;;
  "simctl ui SIM-123 appearance dark") printf dark > "$HOME/ios-mode" ;;
  "simctl ui SIM-123 appearance light") printf light > "$HOME/ios-mode" ;;
  *) exit 1 ;;
esac
EOF
  chmod +x "$HOME/bin/adb" "$HOME/bin/xcrun"
}

teardown() { rm -rf "$HOME"; }

add_sim() {
  printf '%s' '{"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-18-0":[{"state":"Booted","udid":"SIM-123","name":"iPhone","isAvailable":true}],"com.apple.CoreSimulator.SimRuntime.tvOS-18-0":[{"state":"Booted","udid":"TV-1","name":"TV"}]}}' > "$HOME/sims"
}

@test "dm help is discoverable" {
  run "$(dt_bin)" dm
  [ "$status" -eq 0 ]
  [[ "$output" == *"dt dm on"* ]]
}

@test "dm Android on and off verify configured mode" {
  run "$(dt_bin)" dm on
  [ "$status" -eq 0 ]
  [[ "$output" == *"Dark mode ON"* ]]
  [ "$(cat "$HOME/android-mode")" = yes ]
  run "$(dt_bin)" dm off
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/android-mode")" = no ]
  printf auto > "$HOME/android-mode"
  run "$(dt_bin)" dm status
  [ "$status" -eq 0 ]
  [[ "$output" == *"Dark mode AUTO"* ]]
}

@test "dm iOS on and off and cross-platform switching" {
  add_sim
  run bash -c 'printf "2\n" | "$1" dm switch' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" != *"TV-1"* ]]
  [ "$(cat "$HOME/.dt/dm/device")" = ios:SIM-123 ]
  run "$(dt_bin)" dm on
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/ios-mode")" = dark ]
  [ "$(cat "$HOME/android-mode")" = no ]
  run "$(dt_bin)" dm off
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/ios-mode")" = light ]
  run "$(dt_bin)" dm switch PIXEL
  [ "$status" -eq 0 ]
  run "$(dt_bin)" dm on
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/android-mode")" = yes ]
}

@test "dm rejects unverifiable changes and no available devices" {
  touch "$HOME/refuse"
  run "$(dt_bin)" dm on
  [ "$status" -ne 0 ]
  [[ "$output" == *"could not be verified"* ]]
  printf 'List of devices attached\nPIXEL offline\n' > "$HOME/devices"
  run "$(dt_bin)" dm status
  [ "$status" -ne 0 ]
}

@test "dm install uninstall preserve selected target and other shell content" {
  export SHELL=/bin/bash
  export PATH="$(repo_root):$PATH"
  printf '# user config\n' > "$HOME/.bashrc"
  run "$(dt_bin)" dm install --yes
  [ "$status" -eq 0 ]
  run "$(dt_bin)" dm install --yes
  [ "$status" -eq 0 ]
  [ "$(grep -c '^# dt:dm start$' "$HOME/.bashrc")" -eq 1 ]
  run bash --noprofile --norc -c 'set -e; source "$HOME/.bashrc"; dm on; dm off; dm uninstall --yes'
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/.bashrc")" = '# user config' ]
  [ "$(cat "$HOME/.dt/dm/device")" = android:PIXEL ]
}
