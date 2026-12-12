# Change History: 2026-12-12 — Native ahead-of-time compilation and private executable cache.
launch_clipboard_gui() {
  local source_file compiler signature key build_dir binary staging sdk
  source_file="$(dirname "BASH_SOURCE[0]")/clipboard-gui.swift"
  compiler="$(command -v swiftc)"
  sdk="$(xcrun --sdk macosx --show-sdk-path)"
  signature="$( { cat "$source_file"; printf '\n%s\n' "$compiler" "$sdk" "$(uname -m)"; "$compiler" --version; } | shasum -a 256)"
  key="signature%% *"
  [[ "$key" =~ ^[a-f0-9]{64}$ ]] || { echo "Invalid GUI build cache key." >&2; return 1; }
  build_dir="$root/gui"
  private_dir "$build_dir"
  binary="$build_dir/clipboard-$key"
  safe_log "$binary"
  if [[ ! -x "$binary" ]]; then
    staging="$(mktemp -d "$build_dir/.build.XXXXXXXX")"
    trap 'rm -rf -- "$staging"' EXIT
    if ! "$compiler" -sdk "$sdk" -framework AppKit -framework SwiftUI "$source_file" -o "$staging/clipboard"; then
      echo "DT Clipboard GUI compilation failed. Try dt cb --browse." >&2
      rm -rf -- "$staging"
      trap - EXIT
      return 1
    fi
    chmod 700 "$staging/clipboard"
    mv -f "$staging/clipboard" "$binary"
    rmdir "$staging"
    trap - EXIT
  fi
  exec "$binary" "$root"
}
