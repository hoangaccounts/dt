#!/usr/bin/env bats
# Change History: 2026-12-04 — Bulk shortcut lifecycle and safety tests.
load "support/test_helpers.bash"

setup() {
  export HOME="$(make_temp_home)"
  export SHELL=/bin/bash
  export PATH="$HOME/.local/bin:$PATH"
  printf '# personal shell config\n' > "$HOME/.bashrc"
}

teardown() { rm -rf "$HOME"; }

@test "bulk dry run lists shortcut providers without changes" {
  run "$(dt_bin)" install all --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"alang, aloc"* ]]
  [[ "$output" == *"jd, jump-dir"* ]]
  [ ! -e "$HOME/.local/bin/dt" ]
  [ "$(cat "$HOME/.bashrc")" = '# personal shell config' ]
}

@test "bulk install and uninstall preserve user settings" {
  run "$(dt_bin)" install all --yes
  [ "$status" -eq 0 ]
  [ -L "$HOME/.local/bin/dt" ]
  for tool in dh dm tb fs st alang aloc; do
    grep -F "$tool()" "$HOME/.bashrc"
  done
  mkdir -p "$HOME/.dt/fs"
  printf 'android:PIXEL\n' > "$HOME/.dt/fs/device"
  cp "$HOME/.bashrc" "$HOME/after-install"
  run "$(dt_bin)" install all --yes
  [ "$status" -eq 0 ]
  cmp "$HOME/.bashrc" "$HOME/after-install"
  run "$(dt_bin)" uninstall all --yes
  [ "$status" -eq 0 ]
  [ ! -L "$HOME/.local/bin/dt" ]
  [ "$(cat "$HOME/.dt/fs/device")" = android:PIXEL ]
  grep -Fx '# personal shell config' "$HOME/.bashrc"
  ! grep -F 'dt:fs start' "$HOME/.bashrc"
  ! grep -F 'dt:dh start' "$HOME/.bashrc"
}

@test "bulk refuses to remove other checkout launcher" {
  mkdir -p "$HOME/.local/bin"
  ln -s /unrelated/dt "$HOME/.local/bin/dt"
  run "$(dt_bin)" uninstall all --yes
  [ "$status" -ne 0 ]
  [ "$(readlink "$HOME/.local/bin/dt")" = /unrelated/dt ]
}
