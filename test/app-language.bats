#!/usr/bin/env bats
# Change History: 2026-11-29 — Add mocked language switching tests.
# 2026-11-29 — Cover interactive config and saved default reuse.
# 2026-11-29 — Cover physical-first ordering and installed app discovery.
# 2026-11-29 — Test shell shortcut lifecycle and existing alias protection.
# 2026-11-29 — Cover numbered language switching and invalid selection.
# 2026-11-29 — Verify direct command help.
# 2026-11-29 — Cover global target reuse, project profiles and first-use switch.
# 2026-11-29 — Supply complete Android target in direct-switch test and cover Android first-use setup.
# 2026-11-29 — Cover active status, unconfigured status and project status.
# 2026-11-29 — Cover detected languages and labeled fallback.
load "support/test_helpers.bash"
setup() {
  export HOME="$(make_temp_home)"
  mkdir -p "$HOME/bin" "$HOME/project/.git"
  export PATH="$HOME/bin:$PATH"
  cd "$HOME/project"
  cat >"$HOME/bin/xcrun" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
  "simctl list") echo '{"devices":{"iOS":[{"state":"Booted","udid":"SIM-123","name":"Simulator"}]}}' ;;
  "xcdevice list") echo '[{"available":true,"simulator":false,"platform":"com.apple.platform.iphoneos","identifier":"PHONE-123","name":"Phone"}]' ;;
  "devicectl device")
    if [[ "$3 $4" == "info apps" ]]; then
      printf '%s' '{"result":{"apps":[{"bundleIdentifier":"com.example.app","name":"Demo"},{"bundleIdentifier":"com.example.other","name":"Other"},{"bundleIdentifier":"com.apple.Preferences","name":"Settings"}]}}' >"${!#}"
    else
      printf '%s\n' "$@"
    fi ;;
  "simctl listapps") echo '{}' ;;
  *) printf '%s\n' "$@" ;;
esac
EOF
  cat >"$HOME/bin/adb" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  "devices -l") printf 'List of devices attached\nSERIAL-123 device model:Test\n' ;;
  *"getprop ro.build.version.sdk") echo 34 ;;
  *"pm list packages -3") echo 'package:com.example.app' ;;
  *"resolve-activity"*) echo 'com.example.app/.MainActivity' ;;
  *"set-app-locales"*) : ;;
  *"get-app-locales"*) echo 'Locales for com.example.app for user 0 are [fr]' ;;
  *) printf '%s\n' "$@" ;;
esac
EOF
  cat >"$HOME/bin/plutil" <<'EOF'
#!/usr/bin/env bash
cat >/dev/null
echo '{"com.example.app":{"ApplicationType":"User","CFBundleDisplayName":"Demo"}}'
EOF
  chmod +x "$HOME/bin/xcrun" "$HOME/bin/adb" "$HOME/bin/plutil"
}
teardown() { rm -rf "$HOME"; }

@test "language list contains 21 codes" {
  run "$(dt_bin)" al list
  [ "$status" -eq 0 ]
  [ "$(echo "$output" | grep -c 
  [[ "$output" == *German* ]]
}
@test "physical iOS launches with selected language" {
  run "$(dt_bin)" al ios de --app com.example.app --device PHONE-123 --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"--terminate-existing com.example.app -- -AppleLanguages"* ]]
}
@test "saved project defaults select simulator" {
  run "$(dt_bin)" al config ios --app com.example.app --device SIM-123 --yes
  [ "$status" -eq 0 ]
  run "$(dt_bin)" al fr --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"simctl launch --terminate-running-process SIM-123"* ]]
}
@test "ambiguous devices fail safely" {
  run "$(dt_bin)" al ios de --app com.example.app
  [ "$status" -ne 0 ]
  [[ "$output" == *"No unique available device"* ]]
}
@test "Android locale is verified before restart" {
  run "$(dt_bin)" al android fr --app com.example.app --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"force-stop"* ]]
  [[ "$output" == *"com.example.app/.MainActivity"* ]]
}
@test "Android reset omits locales option" {
  run "$(dt_bin)" al android reset --app com.example.app --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"set-app-locales com.example.app"* ]]
  [[ "$output" != *"--locales"* ]]
}
@test "Android persistent locale requires confirmation" {
  run "$(dt_bin)" al android fr --app com.example.app
  [ "$status" -ne 0 ]
  [[ "$output" == *"Confirmation required"* ]]
}

@test "interactive config detects app and lets user choose physical device" {
  mkdir -p Demo.xcodeproj
  printf 'PRODUCT_BUNDLE_IDENTIFIER = com.example.app;\n' > Demo.xcodeproj/project.pbxproj
  run bash -c 'printf "\n1\n\n" | "$1" al config --yes' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Selected: ios | com.example.app | PHONE-123"* ]]
  run "$(dt_bin)" al de --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"--device PHONE-123"* ]]
  run bash -c 'printf "\n\n\n" | "$1" al config --yes' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Selected: ios | com.example.app | PHONE-123"* ]]
}
@test "interactive config dry run does not save defaults" {
  run bash -c 'printf "1\n1\n1\n" | "$1" al config --dry-run' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [ ! -d "$HOME/.dt/app-language" ]
}

@test "physical devices first and installed apps selectable without project metadata" {
  run bash -c 'printf "1\n1\n2\n" | "$1" al config --yes' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"1. Phone (physical)"* ]]
  [[ "$output" == *"2. Simulator (simulator)"* ]]
  [[ "$output" == *"1. Demo — com.example.app"* ]]
  [[ "$output" == *"2. Other — com.example.other"* ]]
  [[ "$output" != *"com.apple.Preferences"* ]]
  [[ "$output" == *"Selected: ios | com.example.other | PHONE-123"* ]]
}

@test "al install is idempotent and direct shortcut forwards arguments" {
  export SHELL=/bin/bash
  printf '# user configuration\n' > "$HOME/.bashrc"
  run "$(dt_bin)" al install --yes
  [ "$status" -eq 0 ]
  run "$(dt_bin)" al install --yes
  [ "$status" -eq 0 ]
  [ "$(grep -c '^# dt:app-language start$' "$HOME/.bashrc")" -eq 1 ]
  export PATH="$(repo_root):$PATH"
  run bash --noprofile --norc -c 'source "$HOME/.bashrc"; al list'
  [ "$status" -eq 0 ]
  [[ "$output" == *German* ]]
  run "$(dt_bin)" al status
  [ "$status" -eq 0 ]
  [[ "$output" == *"Installed: yes"* ]]
  run "$(dt_bin)" al uninstall --yes
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/.bashrc")" = '# user configuration' ]
  run "$(dt_bin)" al status
  [ "$status" -eq 0 ]
  [[ "$output" == *"Installed: no"* ]]
}

@test "al install refuses to replace existing alias" {
  export SHELL=/bin/bash
  printf "alias al='ls -a'\n" > "$HOME/.bashrc"
  run "$(dt_bin)" al install --yes
  [ "$status" -ne 0 ]
  [[ "$output" == *"Existing al shortcut"* ]]
  [ "$(cat "$HOME/.bashrc")" = "alias al='ls -a'" ]
}

@test "al install dry run leaves zshrc untouched" {
  export SHELL=/bin/zsh
  run "$(dt_bin)" al install --dry-run
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.zshrc" ]
}

@test "al install adds a zsh shortcut and uninstall preserves project config" {
  export SHELL=/bin/zsh
  run "$(dt_bin)" al config ios --app com.example.app --device PHONE-123 --yes
  [ "$status" -eq 0 ]
  run "$(dt_bin)" al install --yes
  [ "$status" -eq 0 ]
  grep -Fq 'al() { command dt al "$@"; }' "$HOME/.zshrc"
  run "$(dt_bin)" al uninstall --yes
  [ "$status" -eq 0 ]
  run "$(dt_bin)" al de --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"--device PHONE-123"* ]]
}

@test "switch lists names and codes and accepts a number" {
  run "$(dt_bin)" al config ios --app com.example.app --device PHONE-123 --yes
  [ "$status" -eq 0 ]
  run bash -c 'printf "0\n999\n8\n" | "$1" al switch --dry-run' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"1. Bulgarian (bg)"* ]]
  [[ "$output" == *"8. German (de)"* ]]
  [[ "$output" == *"21. Welsh (cy)"* ]]
  [[ "$output" == *"Choose a number from the list."* ]]
  [[ "$output" == *"-AppleLanguages"* ]]
  [[ "$output" == *"(de)"* ]]
}
@test "switch accepts Android platform and selected language" {
  run bash -c 'printf "7\n" | "$1" al switch android --app com.example.app --device SERIAL-123 --dry-run' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"7. French (fr)"* ]]
  [[ "$output" == *"--locales fr"* ]]
}

@test "app language help documents direct commands" {
  run "$(dt_bin)" al --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"al <language>"* ]]
  [[ "$output" == *"al switch"* ]]
  [[ "$output" == *"al config"* ]]
  [[ "$output" == *"al de"* ]]
  [[ "$output" != *"[words ...]"* ]]
  run "$(dt_bin)" al help
  [ "$status" -eq 0 ]
  [[ "$output" == *"al <language>"* ]]
  run "$(dt_bin)" help al
  [ "$status" -eq 0 ]
  [[ "$output" == *"al <language>"* ]]
}

@test "active app and device are reusable from any directory" {
  run "$(dt_bin)" al config ios --app com.example.app --device PHONE-123 --yes
  [ "$status" -eq 0 ]
  mkdir "$HOME/elsewhere"
  cd "$HOME/elsewhere"
  run bash -c 'printf "8\n" | "$1" al switch --dry-run' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"--device PHONE-123"* ]]
  [[ "$output" == *"(de)"* ]]
  [[ "$output" != *"Starting setup"* ]]
}
@test "unconfigured switch launches config then language selection" {
  run bash -c 'printf "1\n1\n1\n8\n" | "$1" al switch --yes' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Starting setup"* ]]
  [[ "$output" == *"Saved ios defaults globally."* ]]
  [[ "$output" == *"8. German (de)"* ]]
  [[ "$output" == *"(de)"* ]]
  [ -f "$HOME/.dt/app-language/active.json" ]
}
@test "explicit project profile overrides active global target" {
  mkdir Demo.xcodeproj
  run "$(dt_bin)" al config ios --app com.example.app --device PHONE-123 --yes
  [ "$status" -eq 0 ]
  mkdir "$HOME/elsewhere"
  cd "$HOME/elsewhere"
  run "$(dt_bin)" al config ios --app com.example.other --device SIM-123 --yes
  [ "$status" -eq 0 ]
  cd "$HOME/project"
  run "$(dt_bin)" al de --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"SIM-123 com.example.other"* ]]
  run "$(dt_bin)" al de --project --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"PHONE-123"* ]]
  [[ "$output" == *"com.example.app"* ]]
}
@test "single legacy project target works from another directory" {
  mkdir -p "$HOME/.dt/app-language"
  printf '%s\n' '{"ios":{"app":"com.example.app","device":"PHONE-123"}}' > "$HOME/.dt/app-language/legacy.json"
  mkdir "$HOME/elsewhere"
  cd "$HOME/elsewhere"
  run "$(dt_bin)" al de --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"--device PHONE-123"* ]]
}

@test "unconfigured Android switch opens setup and then selects language" {
  run bash -c 'printf "1\n1\n7\n" | "$1" al switch android --yes' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Starting setup"* ]]
  [[ "$output" == *"Selected: android | com.example.app | SERIAL-123"* ]]
  [[ "$output" == *"7. French (fr)"* ]]
  [[ "$output" == *"force-stop"* ]]
  [ -f "$HOME/.dt/app-language/active.json" ]
}

@test "status displays saved global config without device discovery" {
  run "$(dt_bin)" al config ios --app com.example.app --device PHONE-123 --yes
  [ "$status" -eq 0 ]
  rm "$HOME/bin/xcrun"
  mkdir "$HOME/elsewhere"
  cd "$HOME/elsewhere"
  run "$(dt_bin)" al status
  [ "$status" -eq 0 ]
  [[ "$output" == *"Configuration: global"* ]]
  [[ "$output" == *"Platform:      iOS"* ]]
  [[ "$output" == *"App ID:        com.example.app"* ]]
  [[ "$output" == *"Device ID:     PHONE-123"* ]]
}
@test "status reports unconfigured target without creating settings" {
  run "$(dt_bin)" al status
  [ "$status" -eq 0 ]
  [[ "$output" == *"Configuration: not configured"* ]]
  [ ! -d "$HOME/.dt/app-language" ]
}
@test "status project displays local profile instead of global target" {
  mkdir Demo.xcodeproj
  run "$(dt_bin)" al config ios --app com.example.app --device PHONE-123 --yes
  [ "$status" -eq 0 ]
  mkdir "$HOME/elsewhere"
  cd "$HOME/elsewhere"
  run "$(dt_bin)" al config android --app com.example.other --device SERIAL-123 --yes
  [ "$status" -eq 0 ]
  cd "$HOME/project"
  run "$(dt_bin)" al status
  [ "$status" -eq 0 ]
  [[ "$output" == *"Platform:      Android"* ]]
  run "$(dt_bin)" al status --project
  [ "$status" -eq 0 ]
  [[ "$output" == *"Configuration: project"* ]]
  [[ "$output" == *"Platform:      iOS"* ]]
  [[ "$output" == *"PHONE-123"* ]]
}
^[a-z][a-z]\t')" -eq 21 ]
  [[ "$output" == *"unverified fallback"* ]]
  [[ "$output" == *German* ]]
}
@test "physical iOS launches with selected language" {
  run "$(dt_bin)" al ios de --app com.example.app --device PHONE-123 --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"--terminate-existing com.example.app -- -AppleLanguages"* ]]
}
@test "saved project defaults select simulator" {
  run "$(dt_bin)" al config ios --app com.example.app --device SIM-123 --yes
  [ "$status" -eq 0 ]
  run "$(dt_bin)" al fr --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"simctl launch --terminate-running-process SIM-123"* ]]
}
@test "ambiguous devices fail safely" {
  run "$(dt_bin)" al ios de --app com.example.app
  [ "$status" -ne 0 ]
  [[ "$output" == *"No unique available device"* ]]
}
@test "Android locale is verified before restart" {
  run "$(dt_bin)" al android fr --app com.example.app --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"force-stop"* ]]
  [[ "$output" == *"com.example.app/.MainActivity"* ]]
}
@test "Android reset omits locales option" {
  run "$(dt_bin)" al android reset --app com.example.app --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"set-app-locales com.example.app"* ]]
  [[ "$output" != *"--locales"* ]]
}
@test "Android persistent locale requires confirmation" {
  run "$(dt_bin)" al android fr --app com.example.app
  [ "$status" -ne 0 ]
  [[ "$output" == *"Confirmation required"* ]]
}

@test "interactive config detects app and lets user choose physical device" {
  mkdir -p Demo.xcodeproj
  printf 'PRODUCT_BUNDLE_IDENTIFIER = com.example.app;\n' > Demo.xcodeproj/project.pbxproj
  run bash -c 'printf "\n1\n\n" | "$1" al config --yes' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Selected: ios | com.example.app | PHONE-123"* ]]
  run "$(dt_bin)" al de --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"--device PHONE-123"* ]]
  run bash -c 'printf "\n\n\n" | "$1" al config --yes' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Selected: ios | com.example.app | PHONE-123"* ]]
}
@test "interactive config dry run does not save defaults" {
  run bash -c 'printf "1\n1\n1\n" | "$1" al config --dry-run' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [ ! -d "$HOME/.dt/app-language" ]
}

@test "physical devices first and installed apps selectable without project metadata" {
  run bash -c 'printf "1\n1\n2\n" | "$1" al config --yes' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"1. Phone (physical)"* ]]
  [[ "$output" == *"2. Simulator (simulator)"* ]]
  [[ "$output" == *"1. Demo — com.example.app"* ]]
  [[ "$output" == *"2. Other — com.example.other"* ]]
  [[ "$output" != *"com.apple.Preferences"* ]]
  [[ "$output" == *"Selected: ios | com.example.other | PHONE-123"* ]]
}

@test "al install is idempotent and direct shortcut forwards arguments" {
  export SHELL=/bin/bash
  printf '# user configuration\n' > "$HOME/.bashrc"
  run "$(dt_bin)" al install --yes
  [ "$status" -eq 0 ]
  run "$(dt_bin)" al install --yes
  [ "$status" -eq 0 ]
  [ "$(grep -c '^# dt:app-language start$' "$HOME/.bashrc")" -eq 1 ]
  export PATH="$(repo_root):$PATH"
  run bash --noprofile --norc -c 'source "$HOME/.bashrc"; al list'
  [ "$status" -eq 0 ]
  [[ "$output" == *German* ]]
  run "$(dt_bin)" al status
  [ "$status" -eq 0 ]
  [[ "$output" == *"Installed: yes"* ]]
  run "$(dt_bin)" al uninstall --yes
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/.bashrc")" = '# user configuration' ]
  run "$(dt_bin)" al status
  [ "$status" -eq 0 ]
  [[ "$output" == *"Installed: no"* ]]
}

@test "al install refuses to replace existing alias" {
  export SHELL=/bin/bash
  printf "alias al='ls -a'\n" > "$HOME/.bashrc"
  run "$(dt_bin)" al install --yes
  [ "$status" -ne 0 ]
  [[ "$output" == *"Existing al shortcut"* ]]
  [ "$(cat "$HOME/.bashrc")" = "alias al='ls -a'" ]
}

@test "al install dry run leaves zshrc untouched" {
  export SHELL=/bin/zsh
  run "$(dt_bin)" al install --dry-run
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.zshrc" ]
}

@test "al install adds a zsh shortcut and uninstall preserves project config" {
  export SHELL=/bin/zsh
  run "$(dt_bin)" al config ios --app com.example.app --device PHONE-123 --yes
  [ "$status" -eq 0 ]
  run "$(dt_bin)" al install --yes
  [ "$status" -eq 0 ]
  grep -Fq 'al() { command dt al "$@"; }' "$HOME/.zshrc"
  run "$(dt_bin)" al uninstall --yes
  [ "$status" -eq 0 ]
  run "$(dt_bin)" al de --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"--device PHONE-123"* ]]
}

@test "switch lists names and codes and accepts a number" {
  run "$(dt_bin)" al config ios --app com.example.app --device PHONE-123 --yes
  [ "$status" -eq 0 ]
  run bash -c 'printf "0\n999\n8\n" | "$1" al switch --dry-run' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"1. Bulgarian (bg)"* ]]
  [[ "$output" == *"8. German (de)"* ]]
  [[ "$output" == *"21. Welsh (cy)"* ]]
  [[ "$output" == *"Choose a number from the list."* ]]
  [[ "$output" == *"-AppleLanguages"* ]]
  [[ "$output" == *"(de)"* ]]
}
@test "switch accepts Android platform and selected language" {
  run bash -c 'printf "7\n" | "$1" al switch android --app com.example.app --device SERIAL-123 --dry-run' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"7. French (fr)"* ]]
  [[ "$output" == *"--locales fr"* ]]
}

@test "app language help documents direct commands" {
  run "$(dt_bin)" al --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"al <language>"* ]]
  [[ "$output" == *"al switch"* ]]
  [[ "$output" == *"al config"* ]]
  [[ "$output" == *"al de"* ]]
  [[ "$output" != *"[words ...]"* ]]
  run "$(dt_bin)" al help
  [ "$status" -eq 0 ]
  [[ "$output" == *"al <language>"* ]]
  run "$(dt_bin)" help al
  [ "$status" -eq 0 ]
  [[ "$output" == *"al <language>"* ]]
}

@test "active app and device are reusable from any directory" {
  run "$(dt_bin)" al config ios --app com.example.app --device PHONE-123 --yes
  [ "$status" -eq 0 ]
  mkdir "$HOME/elsewhere"
  cd "$HOME/elsewhere"
  run bash -c 'printf "8\n" | "$1" al switch --dry-run' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"--device PHONE-123"* ]]
  [[ "$output" == *"(de)"* ]]
  [[ "$output" != *"Starting setup"* ]]
}
@test "unconfigured switch launches config then language selection" {
  run bash -c 'printf "1\n1\n1\n8\n" | "$1" al switch --yes' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Starting setup"* ]]
  [[ "$output" == *"Saved ios defaults globally."* ]]
  [[ "$output" == *"8. German (de)"* ]]
  [[ "$output" == *"(de)"* ]]
  [ -f "$HOME/.dt/app-language/active.json" ]
}
@test "explicit project profile overrides active global target" {
  mkdir Demo.xcodeproj
  run "$(dt_bin)" al config ios --app com.example.app --device PHONE-123 --yes
  [ "$status" -eq 0 ]
  mkdir "$HOME/elsewhere"
  cd "$HOME/elsewhere"
  run "$(dt_bin)" al config ios --app com.example.other --device SIM-123 --yes
  [ "$status" -eq 0 ]
  cd "$HOME/project"
  run "$(dt_bin)" al de --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"SIM-123 com.example.other"* ]]
  run "$(dt_bin)" al de --project --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"PHONE-123"* ]]
  [[ "$output" == *"com.example.app"* ]]
}
@test "single legacy project target works from another directory" {
  mkdir -p "$HOME/.dt/app-language"
  printf '%s\n' '{"ios":{"app":"com.example.app","device":"PHONE-123"}}' > "$HOME/.dt/app-language/legacy.json"
  mkdir "$HOME/elsewhere"
  cd "$HOME/elsewhere"
  run "$(dt_bin)" al de --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"--device PHONE-123"* ]]
}

@test "unconfigured Android switch opens setup and then selects language" {
  run bash -c 'printf "1\n1\n7\n" | "$1" al switch android --yes' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Starting setup"* ]]
  [[ "$output" == *"Selected: android | com.example.app | SERIAL-123"* ]]
  [[ "$output" == *"7. French (fr)"* ]]
  [[ "$output" == *"force-stop"* ]]
  [ -f "$HOME/.dt/app-language/active.json" ]
}

@test "status displays saved global config without device discovery" {
  run "$(dt_bin)" al config ios --app com.example.app --device PHONE-123 --yes
  [ "$status" -eq 0 ]
  rm "$HOME/bin/xcrun"
  mkdir "$HOME/elsewhere"
  cd "$HOME/elsewhere"
  run "$(dt_bin)" al status
  [ "$status" -eq 0 ]
  [[ "$output" == *"Configuration: global"* ]]
  [[ "$output" == *"Platform:      iOS"* ]]
  [[ "$output" == *"App ID:        com.example.app"* ]]
  [[ "$output" == *"Device ID:     PHONE-123"* ]]
}
@test "status reports unconfigured target without creating settings" {
  run "$(dt_bin)" al status
  [ "$status" -eq 0 ]
  [[ "$output" == *"Configuration: not configured"* ]]
  [ ! -d "$HOME/.dt/app-language" ]
}
@test "status project displays local profile instead of global target" {
  mkdir Demo.xcodeproj
  run "$(dt_bin)" al config ios --app com.example.app --device PHONE-123 --yes
  [ "$status" -eq 0 ]
  mkdir "$HOME/elsewhere"
  cd "$HOME/elsewhere"
  run "$(dt_bin)" al config android --app com.example.other --device SERIAL-123 --yes
  [ "$status" -eq 0 ]
  cd "$HOME/project"
  run "$(dt_bin)" al status
  [ "$status" -eq 0 ]
  [[ "$output" == *"Platform:      Android"* ]]
  run "$(dt_bin)" al status --project
  [ "$status" -eq 0 ]
  [[ "$output" == *"Configuration: project"* ]]
  [[ "$output" == *"Platform:      iOS"* ]]
  [[ "$output" == *"PHONE-123"* ]]
}

@test "iOS catalog languages are remembered outside the project" {
  mkdir Demo.xcodeproj
  printf 'PRODUCT_BUNDLE_IDENTIFIER = com.example.app;\n' > Demo.xcodeproj/project.pbxproj
  printf '%s\n' '{"sourceLanguage":"en","strings":{"hello":{"localizations":{"ja":{},"fr":{}}}}}' > Localizable.xcstrings
  run "$(dt_bin)" al config ios --app com.example.app --device PHONE-123 --yes
  [ "$status" -eq 0 ]
  mkdir "$HOME/elsewhere"
  cd "$HOME/elsewhere"
  run bash -c 'printf "3\n" | "$1" al switch --dry-run' _ "$(dt_bin)"
  [ "$status" -eq 0 ]
  [[ "$output" == *"matching iOS source/build"* ]]
  [[ "$output" == *"1. English (en)"* ]]
  [[ "$output" == *"3. Japanese (ja)"* ]]
  [[ "$output" != *"German (de)"* ]]
  [[ "$output" == *"(ja)"* ]]
  run "$(dt_bin)" al list
  [ "$status" -eq 0 ]
  [[ "$output" == *Japanese* ]]
  [[ "$output" != *German* ]]
}

@test "matching built iOS app discovered from any directory" {
  bundle="$HOME/Library/Developer/Xcode/DerivedData/Demo/Build/Products/Debug-iphoneos/Demo.app"
  mkdir -p "$bundle/fr.lproj" "$bundle/Base.lproj"
  python3 -c 'import plistlib,sys; plistlib.dump({"CFBundleIdentifier":"com.example.app","CFBundleDevelopmentRegion":"en"},open(sys.argv[1],"wb"))' "$bundle/Info.plist"
  run "$(dt_bin)" al config ios --app com.example.app --device PHONE-123 --yes
  [ "$status" -eq 0 ]
  run "$(dt_bin)" al list
  [ "$status" -eq 0 ]
  [[ "$output" == *"matching local Xcode build"* ]]
  [[ "$output" == *French* ]]
  [[ "$output" == *English* ]]
  [[ "$output" != *German* ]]
}

@test "Android localeConfig source takes precedence over resource folders" {
  mkdir -p app/src/main/res/xml app/src/main/res/values-de
  printf 'applicationId = "com.example.app"\n' > app/build.gradle.kts
  printf '%s\n' '<manifest xmlns:android="http://schemas.android.com/apk/res/android"><application android:localeConfig="@xml/locale_config"/></manifest>' > app/src/main/AndroidManifest.xml
  printf '%s\n' '<locale-config xmlns:android="http://schemas.android.com/apk/res/android"><locale android:name="en"/><locale android:name="es-MX"/></locale-config>' > app/src/main/res/xml/locale_config.xml
  run "$(dt_bin)" al config android --app com.example.app --device SERIAL-123 --yes
  [ "$status" -eq 0 ]
  run "$(dt_bin)" al list
  [ "$status" -eq 0 ]
  [[ "$output" == *"Android localeConfig (source)"* ]]
  [[ "$output" == *"es-MX"* ]]
  [[ "$output" != *German* ]]
}
