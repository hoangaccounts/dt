# Change History: 2026-12-12 — Store complete typed commands on the capture inode and render bounded previews.
capture_command_write() {
  [[ -n "${DT_CAPTURE_COMMAND:-}" ]] || return 0
  if ! command -v xattr >/dev/null 2>&1 || ! xattr -w com.hoangworks.dt.command "$DT_CAPTURE_COMMAND" "$1"; then
    printf 'Warning: command metadata could not be saved; output is still captured.\n' >&2
  fi
  return 0
}
capture_command_read() {
  command -v xattr >/dev/null 2>&1 || return 1
  xattr -p com.hoangworks.dt.command "$1" 2>/dev/null
}
capture_command_preview() {
  local value
  if ! value="$(capture_command_read "$1")" || [[ -z "$value" ]]; then
    printf '(command unavailable)\n' | LC_ALL=C cut -c "1-$2"
    return 0
  fi
  printf '%s\n' "$value" | LC_ALL=C tr '\r\n\t' '   ' | LC_ALL=C tr -c '[:print:]' '?' | LC_ALL=C awk -v n="$2" '
    {sub(/ $/,""); if (length($0)>n && n>3) print substr($0,1,n-3) "..."; else print substr($0,1,n)}
  '
}
capture_output_preview() {
  LC_ALL=C awk -v n="$2" '
    /[^[:space:]]/ {
      line=$0
      gsub(/\302\240/, " ", line)
      gsub(/\t/, " ", line)
      gsub(/[^[:print:]]/, "?", line)
      if (line !~ /[^ ]/) next
      if (length(line)>n) line=n>3 ? substr(line,1,n-3) "..." : substr(line,1,n)
      tail[count%3]=line; count++
    }
    END {
      if (!count) {print substr(NR ? "(blank)" : "(empty)",1,n); exit}
      for(i=(count>3?count-3:0);i<count;i++) print tail[i%3]
    }
  ' "$1"
}
