# Change History: 2026-12-12 — Reversible Zsh command capture integration.
clipboard_hook_manage() (
  local action="$1" rc="${ZDOTDIR:-$HOME}/.zshrc" folder="$HOME/.dt/clipboard"
  shift
  local start='# >>> dt clipboard command capture >>>' end='# <<< dt clipboard command capture <<<'
  local state temp reply
  if [[ $# -gt 1 || ( $# -eq 1 && "$1" != --yes ) ]]; then
    echo 'Expected only --yes.' >&2; return 2
  fi
  if [[ $# -eq 0 ]]; then
    [[ -t 0 ]] || { echo 'Use --yes for noninteractive setup.' >&2; return 2; }
    printf 'Modify the dt-owned clipboard hook in %s? [y/N] ' "$rc"
    IFS= read -r reply || return 1
    [[ "$reply" == [yY] ]] || return 1
  fi
  state=absent
  if [[ -e "$rc" || -L "$rc" ]]; then
    [[ -f "$rc" && -r "$rc" ]] || { echo 'Cannot read Zsh configuration.' >&2; return 1; }
    state="$(awk -v s="$start" -v e="$end" '
      $0==s {if (inside || seen) bad=1; inside=1; seen=1}
      $0==e {if (!inside) bad=1; inside=0}
      END {if (inside || bad) print "invalid"; else if (seen) print "present"; else print "absent"}
    ' "$rc")" || return 1
  fi
  [[ "$state" != invalid ]] || { echo 'Malformed dt clipboard markers; inspect .zshrc first.' >&2; return 1; }
  if [[ "$action" == install ]]; then
    mkdir -p "$folder" || return 1
    private_dir "$folder"
    temp="$(mktemp "$folder/.hook.XXXXXXXX")" || return 1
    trap 'rm -f -- "$temp"' EXIT
    cat > "$temp" <<'ZSH'
# Change History: 2026-12-12 — Export the complete typed command for dt copy invocations.
if [[ -o interactive ]]; then
  autoload -Uz add-zsh-hook
  _dt_clipboard_preexec() {
    unset DT_CAPTURE_COMMAND
    [[ -r "$HOME/.dt/clipboard/hook.zsh" ]] || return 0
    local typed="${1:-${2:-}}" pattern='(^|[|;[:space:]])dt[[:blank:]]+(c|copy)([[:space:];|&]|$)'
    # Only dt copy persists the command. Keep the complete typed pipeline.
    if [[ "$typed" =~ $pattern ]]; then
      export DT_CAPTURE_COMMAND="$typed"
    fi
    return 0
  }
  _dt_clipboard_precmd() {
    unset DT_CAPTURE_COMMAND
    return 0
  }
  add-zsh-hook -d preexec _dt_clipboard_preexec 2>/dev/null || true
  add-zsh-hook -d precmd _dt_clipboard_precmd 2>/dev/null || true
  add-zsh-hook preexec _dt_clipboard_preexec
  add-zsh-hook precmd _dt_clipboard_precmd
fi
ZSH
    mv -f "$temp" "$folder/hook.zsh" || return 1
    if [[ "$state" == absent ]]; then
      printf '\n%s\n%s\n%s\n' "$start" '[[ ! -r "$HOME/.dt/clipboard/hook.zsh" ]] || source "$HOME/.dt/clipboard/hook.zsh"' "$end" >> "$rc" || return 1
    fi
    printf 'Installed. Open a new Terminal tab or run: source "%s"\n' "$rc"
    printf 'Commands are saved locally with captured output. Avoid capturing secrets.\n'
  else
    if [[ "$state" == present ]]; then
      temp="$(mktemp "${TMPDIR:-/tmp}/dt-clipboard-rc.XXXXXXXX")" || return 1
      trap 'rm -f -- "$temp"' EXIT
      awk -v s="$start" -v e="$end" '
        $0==s {inside=1; next} $0==e {inside=0; next} !inside {print}
      ' "$rc" > "$temp" || return 1
      cat "$temp" > "$rc" || return 1
    fi
    rm -f -- "$folder/hook.zsh"
    printf 'Uninstalled. Saved captures are unchanged.\n'
  fi
)
