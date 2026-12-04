#!/usr/bin/env bats
# Change History: 2026-12-04 — Cover two-style menu and legacy migration.
# Change History: 2026-12-04 — Test tap style selection, persistence and cancellation.
# Change History: 2026-12-04 — Cover font scale and tap settings with mocked devices.
load "support/test_helpers.bash"

setup() {
  export HOME="$(make_temp_home)"
  mkdir -p "$HOME/bin"
  export PATH="$HOME/bin:$PATH"
  printf '1.0' > "$HOME/font_scale"
  printf '0' > "$HOME/show_touches"
  printf '0' > "$HOME/pointer_location"
  printf 'large' > "$HOME/ios-size"
  cat > "$HOME/bin/adb" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == "devices -l" ]]; then
  printf 'List of devices attached\nPIXEL device model:Pixel\n'
  exit
fi
[[ "$1" == "-s" && "$2" == PIXEL && "$3" == shell ]] || exit 1
if [[ "$4" == "am get-current-user" ]]; then echo 10; exit; fi
read -r settings flag user action namespace key value <<< "$4"
[[ "$settings" == settings && "$flag" == --user && "$user" == 10 && "$namespace" == system ]] || exit 1
case "$key" in font_scale|show_touches|pointer_location) ;; *) exit 1 ;; esac
case "$action" in
  get) cat "$HOME/$key" ;;
  put) if [[ ! -e "$HOME/refuse" ]]; then printf '%s' "$value" > "$HOME/$key"; fi ;;
  *) exit 1 ;;
esac
EOF
  cat > "$HOME/bin/xcrun" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  "simctl list devices booted -j")
    printf '%s' '{"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-18-0":[{"state":"Booted","udid":"SIM","name":"iPhone"}]}}' ;;
  "simctl ui SIM content_size") cat "$HOME/ios-size" ;;
  "simctl ui SIM content_size "*) printf '%s' "$5" > "$HOME/ios-size" ;;
  *) exit 1 ;;
esac
EOF
  chmod +x "$HOME/bin/adb" "$HOME/bin/xcrun"
}

teardown() { rm -rf "$HOME"; }

@test "fs Android scale and reset use selected user and verify writes" {
  run "$(dt_bin)" dh switch fs PIXEL
  [ "$status" -eq 0 ]
  run "$(dt_bin)" dh fs 2.0
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/font_scale")" = 2.0 ]
  run "$(dt_bin)" fs status
  [[ "$output" == *"2.0x"* ]]
  run "$(dt_bin)" fs 1.0
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/font_scale")" = 1.0 ]
  touch "$HOME/refuse"
  run "$(dt_bin)" fs 2
  [ "$status" -ne 0 ]
}

@test "fs invalid scales fail before changing settings" {
  for value in 0 -1 nan inf invalid; do
    run "$(dt_bin)" fs "$value"
    [ "$status" -ne 0 ]
  done
  [ "$(cat "$HOME/font_scale")" = 1.0 ]
}

@test "fs iOS uses nearest Dynamic Type body category" {
  run "$(dt_bin)" fs switch SIM
  [ "$status" -eq 0 ]
  run "$(dt_bin)" fs 2.0
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/ios-size")" = accessibility-large ]
  [[ "$output" == *"1.94x"* ]]
  run "$(dt_bin)" fs 1.0
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/ios-size")" = large ]
}

@test "st Android shows and hides touches and verifies writes" {
  run "$(dt_bin)" dh switch st PIXEL
  [ "$status" -eq 0 ]
  run "$(dt_bin)" dh st on
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/show_touches")" = 1 ]
  run "$(dt_bin)" st status
  [[ "$output" == *"Show taps ON"* ]]
  touch "$HOME/refuse"
  run "$(dt_bin)" st off
  [ "$status" -ne 0 ]
  rm "$HOME/refuse"
  run "$(dt_bin)" dh st off
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/show_touches")" = 0 ]
}

@test "st interactive styles applies combined style and restores it after off" {
  run "$(dt_bin)" st switch PIXEL
  [ "$status" -eq 0 ]
  run bash -c 'printf "2\n" | "$1" st styles' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Available styles"* ]]
  [[ "$output" != *"3. "* ]]
  [ "$(cat "$HOME/show_touches")" = 1 ]
  [ "$(cat "$HOME/pointer_location")" = 1 ]
  run "$(dt_bin)" st off
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/pointer_location")" = 0 ]
  run "$(dt_bin)" st on
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/pointer_location")" = 1 ]
  run "$(dt_bin)" dh st styles both
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/show_touches")" = 1 ]
  [ "$(cat "$HOME/pointer_location")" = 1 ]
  run "$(dt_bin)" st styles circle
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/pointer_location")" = 0 ]
}

@test "st invalid or canceled style selection leaves settings unchanged" {
  run "$(dt_bin)" st switch PIXEL
  [ "$status" -eq 0 ]
  run "$(dt_bin)" st styles ripple
  [ "$status" -ne 0 ]
  run bash -c '"$1" st styles </dev/null' _ "$(dt_bin)"
  [ "$status" -ne 0 ]
  [ "$(cat "$HOME/show_touches")" = 0 ]
  [ "$(cat "$HOME/pointer_location")" = 0 ]
}

@test "st failed style changes are not saved" {
  run "$(dt_bin)" st switch PIXEL
  [ "$status" -eq 0 ]
  touch "$HOME/refuse"
  run "$(dt_bin)" st styles both
  [ "$status" -ne 0 ]
  rm "$HOME/refuse"
  run "$(dt_bin)" st on
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/show_touches")" = 1 ]
  [ "$(cat "$HOME/pointer_location")" = 0 ]
}

@test "st removes crosshair-only selection and migrates saved legacy styles" {
  run "$(dt_bin)" st switch PIXEL
  [ "$status" -eq 0 ]
  run "$(dt_bin)" st styles crosshair
  [ "$status" -ne 0 ]
  mkdir -p "$HOME/.dt/st/styles"
  key="$(python3 -c 'import hashlib; print(hashlib.sha256(b"PIXEL").hexdigest())')"
  printf 'crosshair\n' > "$HOME/.dt/st/styles/$key"
  run "$(dt_bin)" st on
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/show_touches")" = 1 ]
  [ "$(cat "$HOME/pointer_location")" = 1 ]
  printf '0' > "$HOME/show_touches"
  run "$(dt_bin)" st status
  [ "$status" -eq 0 ]
  [[ "$output" == *"Show taps ON"* ]]
  [[ "$output" == *"external or legacy"* ]]
}
