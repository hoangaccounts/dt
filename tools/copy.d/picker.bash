# Change History: 2026-12-12 — Add current-project numbered clipboard picker, newest first, with live clipboard matching and bounded previews.
# Change History: 2026-12-12 — Display one bounded command line and the last three nonblank output lines per entry.
# Change History: 2026-12-12 — Show total logical output lines alongside each slot, including blank and unterminated lines.
# Change History: 2026-12-12 — Label command and output previews; use cyan and muted gray; adjust width and paging.
# Sourced after cache.bash.
source "$(dirname "${BASH_SOURCE[0]}")/command.bash"
picker_line_count() {
  if [[ "$1" == 1 ]]; then printf '1 line'; else printf '%s lines' "$1"; fi
}
# Keep labels and preview rows within the terminal width.
picker_render_preview() {
  local cmd="$1" output="$2" width="$3" cyan="$4" muted="$5" reset="$6"
  local line max=$((width-1))
  (( max > 0 )) || max=1
  line="   Command: $cmd"
  printf '%s%s%s\n' "$cyan" "${line:0:max}" "$reset"
  line="   Output:"
  printf '%s%s%s\n' "$muted" "${line:0:max}" "$reset"
  while IFS= read -r line; do
    line="     $line"
    printf '%s\n' "${line:0:max}"
  done <<< "$output"
}
project_picker() (
  local name file i current=-1 selected=0 offset=0 page=8 cols=80 rows=24
  local dimensions key suffix digits="" message="" snapshot clipboard_snapshot
  local color="" reset="" green="" inverse="" cyan="" muted="" result
  local -a paths names previews commands counts
  paths=(); names=(); previews=(); commands=(); counts=()
  # Slot names are validated before use; ls sorts by the actual filesystem mtime.
  while IFS= read -r name; do
    [[ "$name" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}\.log$ ]] || continue
    file="$dir/$name"
    [[ -f "$file" && ! -L "$file" && -O "$file" ]] || continue
    paths+=("$file"); names+=("${name%.log}")
  done < <(cd "$dir" && LC_ALL=C ls -1td -- *.log 2>/dev/null)
  if [[ -z "${paths[0]:-}" ]]; then
    printf 'No saved captures in this project.\n'
    return 0
  fi
  clipboard_snapshot="$(mktemp "$root/.picker.XXXXXXXX")" || return 1
  snapshot=""
  trap 'rm -f -- "$clipboard_snapshot"; if [[ -n "$snapshot" ]]; then rm -f -- "$snapshot"; fi' EXIT
  if command -v pbpaste >/dev/null 2>&1 && pbpaste > "$clipboard_snapshot" 2>/dev/null; then
    for i in "${!paths[@]}"; do
      if cmp -s "$clipboard_snapshot" "${paths[$i]}"; then
        current="$i"; selected="$i"; break
      fi
    done
  fi
  if dimensions="$(stty size <&0 2>/dev/null)" && [[ "$dimensions" =~ ^([0-9]+)[[:space:]]+([0-9]+)$ ]]; then
    rows="${BASH_REMATCH[1]}"; cols="${BASH_REMATCH[2]}"
  fi
  (( cols > 0 )) || cols=80
  (( rows > 0 )) || rows=24
  page=$(( (rows-5)/6 ))
  (( page >= 1 )) || page=1
  local limit=$((cols-6))
  (( limit >= 1 )) || limit=1
  for i in "${!paths[@]}"; do
    local command_limit=$((cols-13))
    (( command_limit >= 1 )) || command_limit=1
    commands+=("$(capture_command_preview "${paths[$i]}" "$command_limit")")
    previews+=("$(capture_output_preview "${paths[$i]}" "$limit")")
    counts+=("$(LC_ALL=C awk 'END {print NR+0}' "${paths[$i]}")")
  done
  if [[ -z "${NO_COLOR:-}" && "${TERM:-dumb}" != dumb ]]; then
    green=$'\033[1;32m'; inverse=$'\033[7m'; reset=$'\033[0m'
    cyan=$'\033[36m'; muted=$'\033[2m'
  fi
  # Dumb terminals still get a numbered menu without escape sequences.
  if [[ "${TERM:-dumb}" == dumb ]]; then
    for i in "${!paths[@]}"; do
      color=""
      [[ "$i" != "$current" ]] || color=" [clipboard]"
      printf '%d. %s%s - %s\n' "$((i+1))" "${names[$i]}" "$color" "$(picker_line_count "${counts[$i]}")"
      picker_render_preview "${commands[$i]}" "${previews[$i]}" "$cols" "$cyan" "$muted" "$reset"
    done
    printf 'Number to copy (Enter to cancel): '
    IFS= read -r digits || return 0
    [[ -n "$digits" ]] || return 0
    [[ "$digits" =~ ^[1-9][0-9]{0,8}$ ]] && (( digits <= ${#paths[@]} )) || { echo 'Invalid selection.' >&2; return 2; }
    selected=$((digits-1))
  else
    printf '\033[?1049h\033[?25l'
    trap 'printf "\033[?25h\033[?1049l"; rm -f -- "$clipboard_snapshot"; if [[ -n "$snapshot" ]]; then rm -f -- "$snapshot"; fi' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP
    while true; do
      (( selected >= offset )) || offset="$selected"
      (( selected < offset+page )) || offset=$((selected-page+1))
      printf '\033[H\033[2JClipboard History (newest first)\n\n'
      local end=$((offset+page)) marker label line
      (( end <= ${#paths[@]} )) || end=${#paths[@]}
      for ((i=offset;i<end;i++)); do
        marker=" "; color=""
        if [[ "$i" == "$selected" ]]; then marker=">"; color="$inverse"; fi
        label="$marker $((i+1)). ${names[$i]}"
        if [[ "$i" == "$current" ]]; then
          # Put the current marker first so it survives narrow terminals.
          label="$marker $((i+1)). [clipboard] ${names[$i]}"
          color="$green$color"
        fi
        local count_suffix=" - $(picker_line_count "${counts[$i]}")"
        local label_limit=$((cols-1-${#count_suffix}))
        if (( label_limit > 0 )); then
          if (( ${#label} > label_limit && label_limit > 3 )); then
            label="${label:0:$((label_limit-3))}..."
          else
            label="${label:0:label_limit}"
          fi
          label="$label$count_suffix"
        else
          label="$(picker_line_count "${counts[$i]}")"
        fi
        printf '%s%s%s\n' "$color" "${label:0:cols}" "$reset"

        picker_render_preview "${commands[$i]}" "${previews[$i]}" "$cols" "$cyan" "$muted" "$reset"
      done
      printf '\nUp/Down | Number + Enter | Enter: copy | Esc/q: quit\n'
      if [[ -n "$digits" ]]; then printf 'Number: %s\n' "$digits"; else printf '%s\n' "$message"; fi
      message=""
      IFS= read -rsn1 key || return 0
      case "$key" in
        q|Q) return 0 ;;
        $'\033')
          suffix=""
          if IFS= read -rsn1 -t 1 suffix && [[ "$suffix" == '[' || "$suffix" == O ]] && IFS= read -rsn1 -t 1 key; then
            digits=""
            case "$key" in
              A) (( selected == 0 )) || selected=$((selected-1)) ;;
              B) (( selected+1 >= ${#paths[@]} )) || selected=$((selected+1)) ;;
            esac
          else
            return 0
          fi ;;
        [0-9]) if (( ${#digits} < 9 )); then digits="$digits$key"; fi ;;
        $'\177'|$'\b') digits="${digits%?}" ;;
        "")
          if [[ -n "$digits" ]]; then
            if [[ "$digits" =~ ^[1-9][0-9]{0,8}$ ]] && (( digits <= ${#paths[@]} )); then
              selected=$((digits-1))
            else
              digits=""; message="Invalid number. Try again."; continue
            fi
          fi
          break ;;
      esac
    done
    printf '\033[?25h\033[?1049l'
    trap 'rm -f -- "$clipboard_snapshot"; if [[ -n "$snapshot" ]]; then rm -f -- "$snapshot"; fi' EXIT
  fi
  file="${paths[$selected]}"
  safe_log "$file"
  snapshot="$(mktemp "$root/.picker.XXXXXXXX")" || return 1
  if ! cat "$file" > "$snapshot"; then
    echo 'Capture no longer available.' >&2; return 1
  fi
  if ! command -v pbcopy >/dev/null 2>&1 || ! pbcopy < "$snapshot"; then
    echo 'Clipboard copy failed; capture remains saved.' >&2; return 1
  fi
  printf '%sCopied to clipboard: %s%s\n' "$green" "${names[$selected]}" "$reset"
)
