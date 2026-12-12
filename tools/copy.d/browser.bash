// Change History: 2026-12-12 — Let preview consume available terminal width; prefer live tty dimensions.
# Change History: 2026-12-12 — Align global catalog columns and show local modification timestamps and bounded one-line previews.
# Change History: 2026-12-12 — Repeat terminal selection until explicit exit; refresh catalog between selections.
# Change History: 2026-12-12 — Keep interactive cleanup in a subshell; correct legacy label and support empty catalogs under Bash 3.2.
# Change History: 2026-12-12 — Cross-project terminal listing and interactive copy.
# Source after cache.bash and init_cache.
regular_owned() { [[ -f "$1" && ! -L "$1" && -O "$1" ]]; }
directory_owned() { [[ -d "$1" && ! -L "$1" && -O "$1" ]]; }

collect_captures() {
  capture_paths=()
  capture_labels=()
  local project hash label file name
  for project in "$root/projects"/*; do
    directory_owned "$project" || continue
    hash="${project##*/}"
    [[ "$hash" =~ ^[a-f0-9]{64}$ ]] || continue
    label="Unknown project (${hash:0:12})"
    if regular_owned "$project/scope.path"; then
      label="$(cat "$project/scope.path")"
      [[ -n "$label" ]] || label="Unknown project (${hash:0:12})"
    fi
    for file in "$project"/*.log; do
      regular_owned "$file" || continue
      name="${file##*/}"
      [[ "${name%.log}" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}$ ]] || continue
      capture_paths+=("$file")
      capture_labels+=("$label")
    done
  done
  if regular_owned "$root/dt-copy.log"; then
    capture_paths+=("$root/dt-copy.log")
    capture_labels+=("Legacy unscoped capture")
  fi
}

# Table cells use printable ASCII so escape sequences, tabs and wide characters
# cannot change the terminal layout. The full saved file is never modified.
catalog_text() {
  LC_ALL=C tr '\r\n\t' '   ' | LC_ALL=C tr -c '[:print:]' '?'
}

clip_cell() {
  local value="$1" limit="$2"
  if (( ${#value} > limit )); then
    printf '%s...' "${value:0:$((limit-3))}"
  else
    printf '%s' "$value"
  fi
}

capture_timestamp() {
  local stamp
  if stamp="$(stat -f '%Sm' -t '%Y-%m-%d %H:%M' "$1" 2>/dev/null)"; then
    printf '%s' "$stamp"
  elif stamp="$(stat -c '%y' "$1" 2>/dev/null)"; then
    printf '%s' "${stamp:0:16}"
  else
    printf '%s' '-'
  fi
}

show_captures() {
  local i name size project stamp snippet file
  local pw=7 sw=4 bw=5 nw=3 vw=40 cols="${1:-0}" dimensions
  local LC_ALL=C
  local -a projects slots sizes
  if [[ -z "${capture_paths[0]:-}" ]]; then
    printf 'No saved captures.\n'
    return 0
  fi
  # Fit the actual labels, capped to keep long paths and slot names manageable.
  for i in "${!capture_paths[@]}"; do
    file="${capture_paths[$i]}"
    project="$(printf '%s' "${capture_labels[$i]}" | catalog_text)"
    name="${file##*/}"
    if [[ "$file" == "$root/dt-copy.log" ]]; then name="default.log"; fi
    name="${name%.log}"
    size="$(wc -c < "$file" | tr -d '[:space:]')" || size='-'
    projects[$i]="$project"
    slots[$i]="$name"
    sizes[$i]="$size"
    (( ${#project} <= pw )) || pw="${#project}"
    (( ${#name} <= sw )) || sw="${#name}"
    (( ${#size} <= bw )) || bw="${#size}"
  done
  (( pw <= 32 )) || pw=32
  (( sw <= 18 )) || sw=18
  local count="${#capture_paths[@]}"
  (( ${#count} <= nw )) || nw="${#count}"
  if [[ "$cols" == 0 && -t 1 ]]; then
    # Query the terminal itself first; tput can report a stale/default width.
    if dimensions="$(stty size <&1 2>/dev/null)" && [[ "$dimensions" =~ ^[0-9]+[[:space:]]+([0-9]+)$ ]]; then
      cols="${BASH_REMATCH[1]}"
    else
      cols="$(tput cols 2>/dev/null)" || cols=0
    fi
  fi
  if [[ "$cols" =~ ^[0-9]{1,5}$ ]] && (( cols > 0 )); then
    # Five two-space separators. Preserve timestamp and byte count.
    while (( nw+pw+sw+16+bw+10+12 > cols && pw > 10 )); do pw=$((pw-1)); done
    while (( nw+pw+sw+16+bw+10+12 > cols && sw > 7 )); do sw=$((sw-1)); done
    local available=$((cols-nw-pw-sw-16-bw-10))
    vw="$available"
    (( vw >= 7 )) || vw=7
  fi
  local format='%*s  %-*s  %-*s  %-16s  %*s  %s\n'
  printf "$format" "$nw" '#' "$pw" 'PROJECT' "$sw" 'SLOT' 'UPDATED (LOCAL)' "$bw" 'BYTES' 'PREVIEW'
  for i in "${!capture_paths[@]}"; do
    file="${capture_paths[$i]}"
    project="${projects[$i]}"
    if (( ${#project} > pw )); then
      project="...${project:$(( ${#project}-pw+3 ))}"
    fi
    name="$(clip_cell "${slots[$i]}" "$sw")"
    stamp="$(capture_timestamp "$file")"
    # Read only one byte beyond the preview limit; flatten multiline output.
    if snippet="$(head -c "$((vw+1))" "$file" | catalog_text)"; then
      snippet="$(clip_cell "$snippet" "$vw")"
    else
      snippet='[unavailable]'
    fi
    printf "$format" "$nw" "$((i+1))" "$pw" "$project" "$sw" "$name" "$stamp" "$bw" "${sizes[$i]}" "$snippet"
  done
}

browse_captures() (
  if [[ ! -t 0 ]]; then
    echo "Interactive terminal required; use dt cb --all to list." >&2
    return 2
  fi
  browse_menu
)

browse_menu() {
  local choice
  while true; do
    collect_captures
    printf '\n'
    show_captures
    [[ -n "${capture_paths[0]:-}" ]] || return 0
    printf 'Select capture to copy (q or Enter to quit): ' >&2
    IFS= read -r choice || return 0
    case "$choice" in
      ""|q|Q) return 0 ;;
    esac
    if [[ ! "$choice" =~ ^[1-9][0-9]{0,8}$ ]] || (( choice > ${#capture_paths[@]} )); then
      echo "Invalid selection. Try again." >&2
      continue
    fi
    printf '\n'
    if copy_selected_capture "${capture_paths[$((choice-1))]}"; then
      printf '\nCopied to clipboard.\n'
    else
      printf '\nCopy failed. Select another capture or quit.\n' >&2
    fi
  done
}

copy_selected_capture() (
  log="$1"
  safe_log "$log"
  require_capture
  snapshot="$(mktemp "$root/.browse.XXXXXXXX")" || return 1
  trap 'rm -f "$snapshot"' EXIT
  tee "$snapshot" < "$log" || return 1
  if ! command -v pbcopy >/dev/null 2>&1 || ! pbcopy < "$snapshot"; then
    echo "Clipboard copy failed; capture remains saved." >&2
    return 1
  fi
)
