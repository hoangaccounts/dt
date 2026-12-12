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

show_captures() {
  local i name size
  if [[ -z "${capture_paths[0]:-}" ]]; then
    printf 'No saved captures.\n'
    return 0
  fi
  for i in "${!capture_paths[@]}"; do
    name="${capture_paths[$i]##*/}"
    size="$(wc -c < "${capture_paths[$i]}" | tr -d '[:space:]')"
    if [[ "${capture_paths[$i]}" == "$root/dt-copy.log" ]]; then name="default.log"; fi
    printf '%3d  %s / %s  (%s bytes)\n' "$((i+1))" "${capture_labels[$i]}" "${name%.log}" "$size"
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
