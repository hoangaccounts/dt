# Change History: 2026-12-12 — Fix source path, cache-key expansion, version capture and fail-fast compilation.
# Change History: 2026-12-12 — Native ahead-of-time compilation and private executable cache.

build_clipboard_gui() (
  # Run in a subshell so cleanup retains its staging path on failure.
  staging="$(mktemp -d "$build_dir/.build.XXXXXXXX")" || exit 1
  trap 'rm -rf -- "$staging"' EXIT
  "$compiler" -sdk "$sdk" -framework AppKit -framework SwiftUI "$source_file" -o "$staging/clipboard" &&
    chmod 700 "$staging/clipboard" &&
    mv -f "$staging/clipboard" "$binary"
)

launch_clipboard_gui() {
  local source_file compiler signature key build_dir binary sdk version
  source_file="$1"
  if [[ ! -f "$source_file" || ! -r "$source_file" ]]; then
    echo "DT Clipboard GUI source missing: $source_file" >&2
    return 1
  fi
  compiler="$(command -v swiftc)" || return 1
  sdk="$(xcrun --sdk macosx --show-sdk-path)" || return 1
  version="$("$compiler" --version 2>&1)" || { printf '%s\n' "$version" >&2; return 1; }
  if ! signature="$( { cat "$source_file" || exit 1; printf '\n%s\n' "$compiler" "$sdk" "$(uname -m)" "$version"; } | shasum -a 256)"; then
    echo "Could not compute GUI build cache key." >&2
    return 1
  fi
  key="${signature%% *}"
  [[ "$key" =~ ^[a-f0-9]{64}$ ]] || { echo "Invalid GUI build cache key." >&2; return 1; }
  build_dir="$root/gui"
  private_dir "$build_dir"
  binary="$build_dir/clipboard-$key"
  safe_log "$binary"
  if [[ ! -x "$binary" ]]; then
    if ! build_clipboard_gui; then
      echo "DT Clipboard GUI compilation failed. Try dt cb --browse." >&2
      return 1
    fi
  fi
  exec "$binary" "$root"
}
