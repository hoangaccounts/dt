# Change History: 2026-12-12 — Explicit preview and full clipboard counts in one footer; compact fallback on narrow terminals.
# Change History: 2026-12-12 — Simplify interactive previews to two plain dividers and one clipboard footer with slot and shown/total lines.
# Change History: 2026-12-12 — Current-project tail preview column; terminal-width-aware truncation with four-column margin.
# Change History: 2026-12-12 — Captured/retrieved headers, three-line tail, hidden count and clipboard closing divider.
# Change History: 2026-12-12 — Separate interactive output from the command with a labeled divider and colored status.
# Change History: 2026-12-12 — Show only last nonblank line and a single combined clipboard status.
# Change History: 2026-12-12 — Display aligned logical line and byte counts for project captures.
# Change History: 2026-12-12 — Shared bounded console preview and successful clipboard confirmation.
# Change History: 2026-12-12 — Record project labels for cross-project browsing.
# Change History: 2026-12-12 — Project-scoped named slots, shared validation, inspection and cleanup.
# Change History: 2026-12-12 — Share private log validation and clipboard handling between copy and paste.

private_dir() {
  local path="$1"
  if [[ ! -e "$path" && ! -L "$path" ]]; then
    mkdir -m 700 "$path" 2>/dev/null || true
  fi
  if [[ ! -d "$path" || -L "$path" || ! -O "$path" ]]; then
    echo "Unsafe clipboard cache directory: $path" >&2
    exit 1
  fi
  chmod 700 "$path"
}

safe_log() {
  local path="$1"
  if [[ -L "$path" || ( -e "$path" && ( ! -f "$path" || ! -O "$path" ) ) ]]; then
    echo "Unsafe clipboard cache file: $path" >&2
    exit 1
  fi
}

validate_slot() {
  local LC_ALL=C
  if [[ ! "$1" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}$ ]]; then
    echo "Invalid slot: use 1-64 letters, digits, underscores or hyphens, starting with a letter or digit." >&2
    exit 2
  fi
}

init_cache() {
  slot="$1"
  validate_slot "$slot"
  local project digest
  if project="$(git rev-parse --show-toplevel 2>/dev/null)" && [[ -n "$project" ]]; then
    scope="$(cd -P -- "$project" && pwd -P)"
  else
    scope="$(pwd -P)"
  fi
  if command -v shasum >/dev/null 2>&1; then
    digest="$(printf '%s' "$scope" | shasum -a 256)"
  elif command -v sha256sum >/dev/null 2>&1; then
    digest="$(printf '%s' "$scope" | sha256sum)"
  else
    echo "Missing shasum or sha256sum." >&2
    exit 1
  fi
  digest="${digest%% *}"
  [[ "$digest" =~ ^[a-f0-9]{64}$ ]] || { echo "Invalid project digest" >&2; exit 1; }
  root="${TMPDIR:-/tmp}/dt-copy-${UID}"
  private_dir "$root"
  private_dir "$root/projects"
  dir="$root/projects/$digest"
  private_dir "$dir"
  # Existing scope hashes remain unchanged. Store a display label, not a locator.
  local label="$dir/scope.path" label_tmp
  safe_log "$label"
  if [[ ! -f "$label" ]]; then
    label_tmp="$(mktemp "$dir/.scope.XXXXXXXX")"
    if ! printf '%s' "$scope" > "$label_tmp" || ! mv -f "$label_tmp" "$label"; then
      rm -f "$label_tmp"
      echo "Could not record clipboard project label." >&2
      exit 1
    fi
  fi
  log="$dir/$slot.log"
  safe_log "$log"
}

require_capture() {
  if [[ ! -f "$log" ]]; then
    echo "No saved capture for slot '$slot' in $scope. Pipe a command into dt copy first." >&2
    exit 1
  fi
}

# Leave four columns of breathing room; query the live terminal after resize.
preview_columns() {
  local cols=0 dimensions
  if [[ -t 1 || -t 2 ]]; then
    # Command substitutions redirect stdout, so try the original terminal on
    # stderr or /dev/tty as well.
    if dimensions="$(stty size </dev/tty 2>/dev/null)" && [[ "$dimensions" =~ ^[0-9]+[[:space:]]+([0-9]+)$ ]]; then
      cols="${BASH_REMATCH[1]}"
    else
      cols="$(tput cols 2>/dev/null)" || cols=0
    fi
  fi
  [[ "$cols" =~ ^[0-9]{1,5}$ ]] || cols=0
  (( cols > 0 )) || cols=80
  if (( cols > 4 )); then printf '%s\n' "$((cols-4))"; else printf '1\n'; fi
}

# Use printable ASCII in bounded terminal previews, as in the global catalog.
# Normalize UTF-8 nonbreaking spaces before sanitizing other non-ASCII bytes.
last_preview_line() {
  local limit="$1"
  LC_ALL=C awk -v limit="$limit" '
    /[^[:space:]]/ {
      line = $0
      gsub(/\302\240/, " ", line)
      gsub(/\t/, " ", line)
      gsub(/[^[:print:]]/, "?", line)
      if (line ~ /[^ ]/) last = line
    }
    END {
      if (last == "") last = NR == 0 ? "(empty)" : "(blank)"
      if (length(last) > limit) last = limit > 3 ? substr(last, 1, limit-3) "..." : substr("...", 1, limit)
      print last
    }
  '
}

list_slots() {
  local file name size lines width=4 lw=5 bw=5 i cols="${1:-0}"
  local -a files names sizes counts
  files=(); names=(); sizes=(); counts=()
  for file in "$dir"/*.log; do
    [[ -e "$file" || -L "$file" ]] || continue
    safe_log "$file"
    name="${file##*/}"
    name="${name%.log}"
    size="$(wc -c < "$file" | tr -d '[:space:]')"
    lines="$(awk 'END {print NR+0}' < "$file")"
    (( ${#name} <= width )) || width="${#name}"
    (( ${#lines} <= lw )) || lw="${#lines}"
    (( ${#size} <= bw )) || bw="${#size}"
    files+=("$file"); names+=("$name"); sizes+=("$size"); counts+=("$lines")
  done
  if [[ "$cols" == 0 ]]; then
    if [[ -t 1 ]]; then cols="$(preview_columns)"; else cols=80; fi
  fi
  # Keep metadata compact; use all remaining columns for the preview.
  (( width <= 24 )) || width=24
  while (( width+lw+bw+6+7 > cols && width > 4 )); do width=$((width-1)); done
  local vw=$((cols-width-lw-bw-6))
  printf 'Project: %s\n' "$scope" | LC_ALL=C awk -v n="$cols" '{if(length($0)>n && n>3) print substr($0,1,n-3) "..."; else print substr($0,1,n)}'
  if [[ -z "${files[0]:-}" ]]; then
    printf 'No saved captures.\n'
    return 0
  fi
  if (( vw < 7 )); then
    # Extremely narrow terminals cannot fit four useful columns.
    for i in "${!files[@]}"; do
      printf '%s %sL %sB\n' "${names[$i]}" "${counts[$i]}" "${sizes[$i]}" | LC_ALL=C awk -v n="$cols" '{if(length($0)>n && n>3) print substr($0,1,n-3) "..."; else print substr($0,1,n)}'
    done
    return 0
  fi
  local format='%-*s  %*s  %*s  %s\n'
  printf '\n'
  printf "$format" "$width" SLOT "$lw" LINES "$bw" BYTES PREVIEW
  for i in "${!files[@]}"; do
    name="${names[$i]}"
    if (( ${#name} > width )); then name="${name:0:$((width-3))}..."; fi
    printf "$format" "$width" "$name" "$lw" "${counts[$i]}" "$bw" "${sizes[$i]}" "$(last_preview_line "$vw" < "${files[$i]}")"
  done
}

clear_slot() {
  rm -f -- "$log"
}

clear_project() {
  local file
  for file in "$dir"/*.log; do
    [[ -e "$file" || -L "$file" ]] || continue
    safe_log "$file"
  done
  for file in "$dir"/*.log; do
    [[ -f "$file" ]] || continue
    rm -f -- "$file"
  done
}

copy_to_clipboard() {
  if ! command -v pbcopy >/dev/null 2>&1; then
    echo "pbcopy unavailable; capture saved at $log" >&2
    exit 1
  fi
  if ! pbcopy < "$log"; then
    echo "Clipboard copy failed; capture saved at $log" >&2
    exit 1
  fi
}

# Count all logical lines; preview only the last three nonblank lines.
show_capture_preview() {
  local status="$1" operation="$2" accent="" muted="" reset="" interactive=0 limit=200
  if [[ -t 1 ]]; then
    interactive=1
    limit="$(preview_columns)"
    if [[ -z "${NO_COLOR:-}" && "${TERM:-dumb}" != dumb ]]; then
      muted=$'\033[2m'
      reset=$'\033[0m'
      if [[ "$status" == "Copied to clipboard" ]]; then
        accent=$'\033[1;32m'
      else
        accent=$'\033[1;31m'
      fi
    fi
  fi
  DT_PREVIEW_STATUS="$status" DT_PREVIEW_OPERATION="$operation" \
    DT_PREVIEW_SCOPE="${scope##*/}" DT_PREVIEW_SLOT="$slot" \
    DT_PREVIEW_INTERACTIVE="$interactive" DT_PREVIEW_LIMIT="$limit" DT_PREVIEW_ACCENT="$accent" \
    DT_PREVIEW_MUTED="$muted" DT_PREVIEW_RESET="$reset" LC_ALL=C awk '
    BEGIN { limit = ENVIRON["DT_PREVIEW_LIMIT"] + 0 }
    function fit(s, n) { return length(s) <= n ? s : (n > 3 ? substr(s,1,n-3) "..." : substr("...",1,n)) }
    /[^[:space:]]/ {
      line = $0
      gsub(/\302\240/, " ", line)
      gsub(/\t/, " ", line)
      gsub(/[^[:print:]]/, "?", line)
      if (line !~ /[^ ]/) next
      pos = count % 3
      clipped[pos] = length(line) > limit
      tail[pos] = fit(line, limit)
      count++
    }
    END {
      shown = count < 3 ? count : 3
      hidden = NR - shown
      anyclip = 0
      for (i = count - shown; i < count; i++) {
        if (clipped[i % 3]) anyclip = 1
      }
      status = ENVIRON["DT_PREVIEW_STATUS"]
      destination = ENVIRON["DT_PREVIEW_SCOPE"] "/" ENVIRON["DT_PREVIEW_SLOT"]
      accent = ENVIRON["DT_PREVIEW_ACCENT"]
      muted = ENVIRON["DT_PREVIEW_MUTED"]
      reset = ENVIRON["DT_PREVIEW_RESET"]
      interactive = ENVIRON["DT_PREVIEW_INTERACTIVE"] == "1"
      if (interactive) {
        divider = ""
        width = limit < 48 ? limit : 48
        for (j = 0; j < width; j++) divider = divider "─"
        printf "\n%s%s%s\n", muted, divider, reset
      }
      if (shown == 0) print (NR == 0 ? "(empty capture)" : "(blank capture)")
      for (i = count - shown; i < count; i++) print tail[i % 3]
      if (interactive) {
        printf "%s%s%s\n", muted, divider, reset
        success = status == "Copied to clipboard"
        label = success ? sprintf("Copied all %d %s to clipboard", NR, (NR == 1 ? "line" : "lines")) : "Clipboard copy failed"
        symbol = success ? "✓ " : "✗ "
        preview = sprintf("Preview: last %d %s", shown, (shown == 1 ? "line" : "lines"))
        if (shown == 0) preview = "Preview: empty"
        slotname = ENVIRON["DT_PREVIEW_SLOT"]
        # Measure ASCII text plus the single-column separator and checkmark.
        # Shorten only the preview/slot when space is limited; preserve copy status.
        fullwidth = length(preview) + 3 + 2 + length(label) + 3 + length(slotname)
        if (fullwidth <= limit) {
          printf "%s%s · %s%s%s%s%s · %s%s\n\n", muted, preview, accent, symbol, label, reset, muted, slotname, reset
        } else if (length(label) + 2 <= limit) {
          available = limit - length(label) - 2
          if (available >= 7) {
            shortlabel = sprintf("Last %d", shown)
            if (length(shortlabel) + 3 <= available) {
              printf "%s%s · %s%s%s%s", muted, shortlabel, accent, symbol, label, reset
              available -= length(shortlabel) + 3
            } else {
              printf "%s%s%s%s", accent, symbol, label, reset
            }
            if (available >= 5) printf "%s · %s%s", muted, fit(slotname, available-3), reset
            printf "\n\n"
          } else {
            printf "%s%s%s%s\n\n", accent, symbol, label, reset
          }
        } else {
          compact = success ? sprintf("Copied %d %s", NR, (NR == 1 ? "line" : "lines")) : "Copy failed"
          printf "%s%s%s\n\n", accent, fit(compact,limit), reset
        }
      } else {
        printf "%s · %s · %d total %s", status, destination, NR, (NR == 1 ? "line" : "lines")
        if (hidden > 0) printf " · %d hidden", hidden
        if (anyclip) printf " · preview clipped"
        printf "\n"
      }
    }
  '
}
