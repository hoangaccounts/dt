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

list_slots() {
  printf 'Project: %s\n' "$scope"
  local file name size lines width=4
  local -a files
  files=()
  for file in "$dir"/*.log; do
    [[ -e "$file" || -L "$file" ]] || continue
    safe_log "$file"
    name="${file##*/}"
    name="${name%.log}"
    (( ${#name} <= width )) || width="${#name}"
    files+=("$file")
  done
  if [[ -z "${files[0]:-}" ]]; then
    printf 'No saved captures.\n'
    return 0
  fi
  printf '\n%-*s  %12s  %12s\n' "$width" SLOT LINES BYTES
  for file in "${files[@]}"; do
    name="${file##*/}"
    size="$(wc -c < "$file" | tr -d '[:space:]')"
    lines="$(awk 'END {print NR+0}' < "$file")"
    printf '%-*s  %12s  %12s\n' "$width" "${name%.log}" "$lines" "$size"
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

# Consume the whole capture to count logical lines, including an unterminated
# last line. Only the preview is sanitized/truncated; saved bytes are unchanged.
show_capture_preview() {
  awk '
    BEGIN { budget = 400; limit = 5; shown = 0; partial = 0 }
    NR <= limit && budget > 0 && !partial {
      line = $0
      gsub(/\t/, " ", line)
      gsub(/[[:cntrl:]]/, "?", line)
      if (length(line) <= budget) {
        print line
        budget -= length(line)
        shown++
      } else if (budget >= 4) {
        print substr(line, 1, budget - 3) "..."
        partial = 1
        budget = 0
      } else {
        budget = 0
      }
    }
    END {
      hidden = NR - shown - partial
      if (NR == 0) print "(empty capture)"
      if (partial) print "[Last preview line truncated]"
      if (hidden > 0) printf "[%d additional %s hidden]\n", hidden, (hidden == 1 ? "line" : "lines")
      printf "[%d total %s]\n", NR, (NR == 1 ? "line" : "lines")
    }
  '
}

report_capture_copied() {
  printf 'Full output copied to clipboard · %s / %s\n' "${scope##*/}" "$slot"
}
