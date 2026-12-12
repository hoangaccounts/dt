# Change History: 2026-12-12 — Share private log validation and clipboard handling between copy and paste.
dir="${TMPDIR:-/tmp}/dt-copy-${UID}"
log="$dir/dt-copy.log"
if [[ ! -e "$dir" && ! -L "$dir" ]]; then
  mkdir -m 700 "$dir" 2>/dev/null || true
fi
if [[ ! -d "$dir" || -L "$dir" || ! -O "$dir" ]]; then
  echo "Unsafe clipboard cache directory: $dir" >&2
  exit 1
fi
chmod 700 "$dir"
if [[ -L "$log" || ( -e "$log" && ( ! -f "$log" || ! -O "$log" ) ) ]]; then
  echo "Unsafe clipboard cache file: $log" >&2
  exit 1
fi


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
