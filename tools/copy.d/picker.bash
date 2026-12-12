# Change History: 2026-12-12 — Add current-project numbered clipboard picker with live clipboard matching.
# Change History: 2026-12-12 — Display recorded commands, output previews and total logical line counts.
# Change History: 2026-12-12 — Replace stacked previews with aligned single-row tables, shared tt project colors and read-only full detail.
# Change History: 2026-12-12 — Preview Up/Down moves one screenful at a time, matching Space/b; list navigation remains row-by-row.
# Change History: 2026-12-12 — Show current and total preview pages alongside the existing rendered-row range.
source "$(dirname "${BASH_SOURCE[0]}")/command.bash"
source "$(dirname "${BASH_SOURCE[0]}")/browser.bash"

picker_clean() { LC_ALL=C tr '\r\n\t' '   ' | LC_ALL=C tr -c '[:print:]' '?'; }
picker_cell() {
  local LC_ALL=C value="$1" width="$2"
  if (( ${#value} > width )); then
    if (( width > 3 )); then value="${value:0:$((width-3))}..."; else value="${value:0:width}"; fi
  fi
  printf '%s' "$value"
}
picker_color() {
  case "$1" in
    green) printf '\033[32m';; yellow) printf '\033[33m';; purple) printf '\033[35m';;
    blue) printf '\033[34m';; red) printf '\033[31m';; orange) printf '\033[38;5;208m';;
    brown) printf '\033[38;5;130m';; black) printf '\033[90m';; white) printf '\033[37m';;
  esac
  return 0
}
picker_project() {
  local file="$1" location="$2" registry="$HOME/.dt/tab-title/colors.tsv" key row="" ignored
  local name="${location##*/}"
  project_color=""
  key="${file%/*}"; key="${key##*/}"
  if [[ "$key" =~ ^[a-f0-9]{64}$ && -r "$registry" ]]; then
    row="$(awk -F '\t' -v k="$key" '$1==k {print; exit}' "$registry")"
    if [[ -n "$row" ]]; then IFS=$'\t' read -r ignored project_color name ignored <<< "$row"; fi
  fi
  project_name="$(printf '%s' "${name:-/}" | picker_clean)"
}
picker_mtime() {
  local value
  if value="$(stat -f '%m' "$1" 2>/dev/null)" && [[ "$value" =~ ^[0-9]+$ ]]; then printf '%s' "$value"
  elif value="$(stat -c '%Y' "$1" 2>/dev/null)" && [[ "$value" =~ ^[0-9]+$ ]]; then printf '%s' "$value"
  else printf 0; fi
}
picker_widths() {
  local available n="$1" max="$2"
  nw=$((${#n}+2)); (( nw >= 3 )) || nw=3
  lw=${#max}; (( lw >= 5 )) || lw=5
  available=$((cols-1-nw-lw-8))
  pw=0
  if [[ "$mode" == all ]]; then
    available=$((available-2))
    pw=$((available/5)); (( pw >= 1 )) || pw=1; (( pw <= 24 )) || pw=24
    available=$((available-pw))
  fi
  (( available >= 3 )) || available=3
  sw=$((available/5)); cw=$((available*2/5))
  (( sw >= 1 )) || sw=1; (( sw <= 20 )) || sw=20
  (( cw >= 1 )) || cw=1
  ow=$((available-sw-cw)); (( ow >= 1 )) || ow=1
}
picker_row() {
  local number="$1" project="$2" name="$3" lines="$4" cmd="$5" output="$6" tint="$7" highlight="$8"
  local LC_ALL=C a b="" c
  a="$(printf '%-*s  ' "$nw" "$(picker_cell "$number" "$nw")")"
  if [[ "$mode" == all ]]; then
    b="$(printf '%-*s  ' "$pw" "$(picker_cell "$project" "$pw")")"
  fi
  c="$(printf '%-*s  %*s  %-*s  %s' "$sw" "$(picker_cell "$name" "$sw")" "$lw" "$(picker_cell "$lines" "$lw")" "$cw" "$(picker_cell "$cmd" "$cw")" "$(picker_cell "$output" "$ow")")"
  if (( ${#a}+${#b}+${#c} >= cols )); then
    local plain="$a$b$c"
    printf '%s\n' "${plain:0:$((cols-1))}"
  else
    printf '%s%s%s%s%s%s%s%s\n' "$highlight" "$a" "$tint" "$b" "$reset" "$highlight" "$c" "$reset"
  fi
}
# Wrap full text into safe display rows; never execute saved terminal escapes.
picker_detail_rows() {
  LC_ALL=C awk -v w="$2" '
    {gsub(/\302\240/," "); gsub(/\t/," "); gsub(/[^[:print:]]/,"?");
     if (!length($0)) {print ""; next}
     for(i=1;i<=length($0);i+=w) print substr($0,i,w)}
    END {if (!NR) print "(empty capture)"}
  ' "$1"
}
picker_key() {
  local k s
  IFS= read -rsn1 k || { key=eof; return; }
  if [[ "$k" == $'\033' ]]; then
    if IFS= read -rsn1 -t 1 s && [[ "$s" == '[' || "$s" == O ]] && IFS= read -rsn1 -t 1 k; then
      case "$k" in A) key=up;; B) key=down;; C) key=right;; D) key=left;; *) key=other;; esac
    else key=escape; fi
  elif [[ -z "$k" ]]; then key=enter
  elif [[ "$k" == $'\177' || "$k" == $'\b' ]]; then key=backspace
  else key="$k"; fi
}
# Read-only full detail. The command/header can scroll too, so no text is lost.
# Page counts use wrapped display rows, including the preview header.
picker_detail_position() {
  local offset="$1" end="$2" total="$3" page="$4" width="$5"
  local current=$(( (offset-1)/page+1 )) pages=$(( (total+page-1)/page ))
  local label="Page $current of $pages | Rows $offset-$end / $total"
  if (( ${#label} > width )); then
    label="Pg $current/$pages | Rows $offset-$end/$total"
  fi
  picker_cell "$label" "$width"
}
picker_detail() (
  local file="$1" name="$2" count="$3" location="$4" project="$5"
  local temp wrapped command stamp total offset=1 page key end divider=""
  local width=$((cols-1))
  (( width > 0 )) || width=1
  page=$((rows-3)); (( page > 0 )) || page=1
  safe_log "$file"
  temp="$(mktemp "$root/.detail.XXXXXXXX")" || return 1
  wrapped=""
  trap 'rm -f -- "$temp"; if [[ -n "$wrapped" ]]; then rm -f -- "$wrapped"; fi' EXIT
  wrapped="$(mktemp "$root/.detail.XXXXXXXX")" || return 1
  command="$(capture_command_read "$file")" || command="(command unavailable)"
  stamp="$(capture_timestamp "$file")"
  printf -v divider '%*s' "$width" ''; divider="${divider// /-}"
  {
    printf 'Command:\n%s\n\n' "$command"
    printf 'Captured: %s (local)\nProject: %s (%s)\nSlot: %s   Lines: %s\n' "$stamp" "$project" "$location" "$name" "$count"
    printf '%s\nOutput:\n' "$divider"
    cat "$file"
  } > "$temp" || return 1
  picker_detail_rows "$temp" "$width" > "$wrapped" || return 1
  total="$(awk 'END{print NR+0}' "$wrapped")"
  while true; do
    end=$((offset+page-1)); (( end <= total )) || end="$total"
    printf '\033[H\033[2J'
    sed -n "${offset},${end}p;${end}q" "$wrapped"
    printf '\033[%d;1H' "$((rows-1))"
    printf '%s\n' "$(picker_cell "Left/Esc: back | Up/Down: page | Space/b: page" "$width")"
    printf '%s' "$(picker_detail_position "$offset" "$end" "$total" "$page" "$width")"
    picker_key
    case "$key" in
      left|escape|q|Q|eof) return 0;;
      up|b) offset=$((offset-page)); (( offset >= 1 )) || offset=1;;
      down|' ') if (( end < total )); then offset=$((offset+page)); fi;;
    esac
  done
)
project_picker() (
  local mode="${1:-project}" name file i j current=-1 selected=0 offset=0 page=8 cols=80 rows=24
  local dimensions key digits="" message="" snapshot="" clipboard_snapshot
  local reset="" green="" inverse="" tint="" highlight="" marker="" project_color="" project_name="" header_color=""
  local nw lw sw cw ow pw max=0 count end
  local -a paths names previews commands counts projects locations colors
  paths=(); names=(); previews=(); commands=(); counts=(); projects=(); locations=(); colors=()
  if [[ "$mode" == all ]]; then
    collect_captures
    # Sort numeric mtime and stable original index; never split arbitrary paths.
    while IFS=' ' read -r _ j; do
      [[ -n "$j" ]] || continue
      paths+=("${capture_paths[$j]}"); locations+=("${capture_labels[$j]}")
    done < <(for j in "${!capture_paths[@]}"; do printf '%s %s\n' "$(picker_mtime "${capture_paths[$j]}")" "$j"; done | LC_ALL=C sort -k1,1nr -k2,2n)
  else
    while IFS= read -r name; do
      [[ "$name" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}\.log$ ]] || continue
      file="$dir/$name"
      regular_owned "$file" || continue
      paths+=("$file"); locations+=("$scope")
    done < <(cd "$dir" && LC_ALL=C ls -1td -- *.log 2>/dev/null)
  fi
  if [[ -z "${paths[0]:-}" ]]; then printf 'No saved captures.\n'; return 0; fi
  clipboard_snapshot="$(mktemp "$root/.picker.XXXXXXXX")" || return 1
  trap 'rm -f -- "$clipboard_snapshot"; if [[ -n "$snapshot" ]]; then rm -f -- "$snapshot"; fi' EXIT
  if command -v pbpaste >/dev/null 2>&1 && pbpaste > "$clipboard_snapshot" 2>/dev/null; then
    for i in "${!paths[@]}"; do
      if cmp -s "$clipboard_snapshot" "${paths[$i]}"; then current="$i"; selected="$i"; break; fi
    done
  fi
  if dimensions="$(stty size <&0 2>/dev/null)" && [[ "$dimensions" =~ ^([0-9]+)[[:space:]]+([0-9]+)$ ]]; then
    rows="${BASH_REMATCH[1]}"; cols="${BASH_REMATCH[2]}"
  fi
  (( cols > 0 )) || cols=80
  (( rows > 0 )) || rows=24
  page=$((rows-5)); (( page > 0 )) || page=1
  for i in "${!paths[@]}"; do
    file="${paths[$i]}"; name="${file##*/}"; name="${name%.log}"
    [[ "$file" != "$root/dt-copy.log" ]] || name=default
    names+=("$name")
    count="$(LC_ALL=C awk 'END{print NR+0}' "$file")"; counts+=("$count")
    (( count <= max )) || max="$count"
    picker_project "$file" "${locations[$i]}"; projects+=("$project_name"); colors+=("$project_color")
  done
  picker_widths "${#paths[@]}" "$max"
  for i in "${!paths[@]}"; do
    commands+=("$(capture_command_preview "${paths[$i]}" "$cw")")
    previews+=("$(last_preview_line "$ow" < "${paths[$i]}")")
  done
  if [[ -z "${NO_COLOR:-}" && "${TERM:-dumb}" != dumb ]]; then
    green=$'\033[1;32m'; inverse=$'\033[7m'; reset=$'\033[0m'
  fi
  if [[ "$mode" != all && -n "$reset" ]]; then header_color="$(picker_color "${colors[0]}")"; fi
  if [[ "${TERM:-dumb}" == dumb ]]; then
    picker_row "#" PROJECT SLOT LINES COMMAND OUTPUT "" ""
    for i in "${!paths[@]}"; do
      marker=" "; [[ "$i" != "$current" ]] || marker='*'
      picker_row "$marker$((i+1))" "${projects[$i]}" "${names[$i]}" "${counts[$i]}" "${commands[$i]}" "${previews[$i]}" "" ""
    done
    printf 'Number to copy (Enter to cancel): '
    IFS= read -r digits || return 0
    [[ -n "$digits" ]] || return 0
    [[ "$digits" =~ ^[1-9][0-9]{0,8}$ ]] && (( digits <= ${#paths[@]} )) || { echo 'Invalid selection.' >&2; return 2; }
    selected=$((digits-1))
  else
    printf '\033[?1049h\033[?25l'
    trap 'printf "\033[?25h\033[?1049l"; rm -f -- "$clipboard_snapshot"; if [[ -n "$snapshot" ]]; then rm -f -- "$snapshot"; fi' EXIT
    trap 'exit 130' INT; trap 'exit 143' TERM; trap 'exit 129' HUP
    while true; do
      (( selected >= offset )) || offset="$selected"
      (( selected < offset+page )) || offset=$((selected-page+1))
      printf '\033[H\033[2J'
      if [[ "$mode" == all ]]; then printf 'Clipboard History - All projects\n'
      else printf '%s%s%s\n' "$header_color" "$(picker_cell "Clipboard History - ${projects[0]}" "$((cols-1))")" "$reset"; fi
      picker_row "#" PROJECT SLOT LINES COMMAND OUTPUT "" ""
      end=$((offset+page)); (( end <= ${#paths[@]} )) || end=${#paths[@]}
      for ((i=offset;i<end;i++)); do
        marker=" "; highlight=""; tint=""
        if [[ "$i" == "$selected" ]]; then marker=">"; highlight="$inverse"; fi
        if [[ "$i" == "$current" ]]; then marker="$marker*"; highlight="$green$highlight"; else marker="$marker "; fi
        if [[ "$mode" == all && -n "$reset" ]]; then tint="$(picker_color "${colors[$i]}")"; fi
        picker_row "$marker$((i+1))" "${projects[$i]}" "${names[$i]}" "${counts[$i]}" "${commands[$i]}" "${previews[$i]}" "$tint" "$highlight"
      done
      printf '\n%s\n' "$(picker_cell 'Up/Down: select | Right: preview | Enter: copy | Esc/q: quit' "$((cols-1))")"
      printf '%s\n' "$(picker_cell "* = clipboard  ${digits:+Number: $digits} $message" "$((cols-1))")"
      message=""
      picker_key
      case "$key" in
        q|Q|escape|eof) return 0;;
        up) digits=""; (( selected == 0 )) || selected=$((selected-1));;
        down) digits=""; (( selected+1 >= ${#paths[@]} )) || selected=$((selected+1));;
        right) digits=""; picker_detail "${paths[$selected]}" "${names[$selected]}" "${counts[$selected]}" "${locations[$selected]}" "${projects[$selected]}" || message="Preview unavailable.";;
        [0-9]) if (( ${#digits} < 9 )); then digits="$digits$key"; fi;;
        backspace) digits="${digits%?}";;
        enter)
          if [[ -n "$digits" ]]; then
            if [[ "$digits" =~ ^[1-9][0-9]{0,8}$ ]] && (( digits <= ${#paths[@]} )); then selected=$((digits-1))
            else digits=""; message="Invalid number. Try again."; continue; fi
          fi
          break;;
      esac
    done
    printf '\033[?25h\033[?1049l'
    trap 'rm -f -- "$clipboard_snapshot"; if [[ -n "$snapshot" ]]; then rm -f -- "$snapshot"; fi' EXIT
  fi
  file="${paths[$selected]}"; safe_log "$file"
  snapshot="$(mktemp "$root/.picker.XXXXXXXX")" || return 1
  if ! cat "$file" > "$snapshot"; then echo 'Capture no longer available.' >&2; return 1; fi
  if ! command -v pbcopy >/dev/null 2>&1 || ! pbcopy < "$snapshot"; then
    echo 'Clipboard copy failed; capture remains saved.' >&2; return 1
  fi
  printf '%sCopied to clipboard: %s%s\n' "$green" "${names[$selected]}" "$reset"
)
