#!/usr/bin/env bats
# Change History: 2026-12-12 — Test project labels, isolation, safety and reversible installation.
setup() {
  export HOME="$BATS_TEST_TMPDIR/home"
  unset ZDOTDIR
  mkdir -p "$HOME" "$BATS_TEST_TMPDIR/repo/sub" "$BATS_TEST_TMPDIR/other"
  TOOL="$BATS_TEST_DIRNAME/../tools/tab-title"
  git init -q "$BATS_TEST_TMPDIR/repo"
  git init -q "$BATS_TEST_TMPDIR/other"
  cd "$BATS_TEST_TMPDIR/repo"
}
@test "automatic title stays the same in subdirectories" {
  run bash "$TOOL" resolve
  [ "$status" -eq 0 ]
  [[ "$output" == *" repo" ]]
  expected="$output"
  cd sub
  run bash "$TOOL" resolve
  [ "$output" = "$expected" ]
}
@test "custom title is literal and scoped to the current repository" {
  run bash "$TOOL" set '🟢 Project $(echo unsafe)'
  [ "$status" -eq 0 ]
  run bash "$TOOL" resolve
  [ "$output" = '🟢 Project $(echo unsafe)' ]
  cd ../other
  run bash "$TOOL" resolve
  [[ "$output" == *" other" ]]
  cd ../repo
  run bash "$TOOL" reset
  [ "$status" -eq 0 ]
  run bash "$TOOL" resolve
  [[ "$output" == *" repo" ]]
}
@test "control characters are rejected" {
  run bash "$TOOL" set $'bad\033]1;injected'
  [ "$status" -ne 0 ]
}
@test "install and uninstall are idempotent and preserve existing shell settings and labels" {
  printf 'export KEEP=1\n' > "$HOME/.zshrc"
  run bash "$TOOL" set '🟡 Custom'
  [ "$status" -eq 0 ]
  run bash "$TOOL" install --yes
  [ "$status" -eq 0 ]
  run bash "$TOOL" install --yes
  [ "$status" -eq 0 ]
  [ "$(grep -c '^# dt:tab-title start$' "$HOME/.zshrc")" -eq 1 ]
  [ -x "$HOME/.dt/tab-title/tool" ]
  run bash "$TOOL" uninstall --yes
  [ "$status" -eq 0 ]
  run bash "$TOOL" uninstall --yes
  [ "$status" -eq 0 ]
  ! grep -q 'dt:tab-title' "$HOME/.zshrc"
  grep -q '^export KEEP=1$' "$HOME/.zshrc"
  run bash "$TOOL" resolve
  [ "$output" = '🟡 Custom' ]
}
@test "outside Git use the directory name" {
  cd "$HOME"
  run bash "$TOOL" resolve
  [ "$output" = '~' ]
}

# Change History: 2026-12-12 — Cover registry assignment, overflow and independent names/colors.
@test "eight unique colors followed by white overflow" {
  local i
  for i in {1..10}; do
    mkdir -p "$BATS_TEST_TMPDIR/project-$i"
    git init -q "$BATS_TEST_TMPDIR/project-$i"
    cd "$BATS_TEST_TMPDIR/project-$i"
    run bash "$TOOL" resolve
    [ "$status" -eq 0 ]
    if (( i > 8 )); then
      [[ "$output" == "⚪ "* ]]
    else
      [[ "$output" != "⚪ "* ]]
    fi
  done
  [ "$(awk -F '\t' '$1 !~ /^#/ && $2!="white" {print $2}' "$HOME/.dt/tab-title/colors.tsv" | sort -u | wc -l | tr -d ' ')" -eq 8 ]
}
@test "list shows assigned names and manual reuse preserves the title" {
  run bash "$TOOL" set GoodStocks
  [ "$status" -eq 0 ]
  run bash "$TOOL" color purple
  [ "$status" -eq 0 ]
  run bash "$TOOL" resolve
  [ "$output" = '🟣 GoodStocks' ]
  cd ../other
  run bash "$TOOL" color purple
  [ "$status" -eq 0 ]
  run bash "$TOOL" list
  [[ "$output" == *'GoodStocks, other'* ]]
  run bash "$TOOL" set ChaChing
  [ "$status" -eq 0 ]
  run bash "$TOOL" resolve
  [ "$output" = '🟣 ChaChing' ]
  run bash "$TOOL" color invalid
  [ "$status" -ne 0 ]
  run bash "$TOOL" resolve
  [ "$output" = '🟣 ChaChing' ]
}

# Change History: 2026-12-12 — Verify stale installed resolver refresh and clean redirected output.
@test "color change upgrades the installed resolver without sourcing zsh" {
  run bash "$TOOL" install --yes
  [ "$status" -eq 0 ]
  printf '#!/bin/bash\nprintf "old title\\n"\n' > "$HOME/.dt/tab-title/tool"
  run bash "$TOOL" color purple
  [ "$status" -eq 0 ]
  [ "$output" = 'Saved: 🟣 repo' ]
  cmp "$TOOL" "$HOME/.dt/tab-title/tool"
  run bash "$HOME/.dt/tab-title/tool" resolve
  [ "$output" = '🟣 repo' ]
}
@test "redirected Apple Terminal color command emits no escape sequences" {
  run env TERM_PROGRAM=Apple_Terminal bash "$TOOL" color blue
  [ "$status" -eq 0 ]
  [ "$output" = 'Saved: 🔵 repo' ]
}
