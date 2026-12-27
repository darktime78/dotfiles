# shellcheck shell=bash
# macOS (Intel MacBook) side of localai. localai-lib.sh sources this on Darwin, first of all.
# The scripts stay the same as on Arch; here is what they need from Linux:
#   GNU tools and bash 5 from MacPorts, systemctl / journalctl / free / xdg-open as functions.
# The services are LaunchAgents (launchd/localai.plist.in): com.localai.router, .fim, .studio
# The first lines must run in macOS' own bash 3.2.

for _d in "$HOME/.local/bin" /usr/local/bin /opt/homebrew/bin /opt/local/sbin /opt/local/bin /opt/local/libexec/gnubin; do
  [ -d "$_d" ] && case ":$PATH:" in ":$_d:"*) ;; *) PATH="$_d:$PATH" ;; esac
done
export PATH
if [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
  for _b in /opt/local/bin/bash /usr/local/bin/bash /opt/homebrew/bin/bash; do
    [ -x "$_b" ] && exec "$_b" "$0" "$@"
  done
  echo "error: localai needs bash 4 or newer: sudo port install bash (arch-local-ai/install.sh does it)" >&2
  exit 1
fi

LOCALAI_DARWIN=1
# no /run/user here: a private folder of yours (presets, sockets)
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-$HOME/Library/Caches/localai/run}"
mkdir -p "$XDG_RUNTIME_DIR" && chmod 700 "$XDG_RUNTIME_DIR"
LOCALAI_LOGS="$HOME/Library/Logs/localai"

_ld_name() { local n="${1%.service}"; echo "${n#localai-}"; }
_ld_label() { echo "com.localai.$(_ld_name "$1")"; }
_ld_plist() { echo "$HOME/Library/LaunchAgents/$(_ld_label "$1").plist"; }
_ld_dom() { echo "gui/$(id -u)"; }
_ld_loaded() { launchctl print "$(_ld_dom)/$(_ld_label "$1")" >/dev/null 2>&1; }
_ld_running() { launchctl print "$(_ld_dom)/$(_ld_label "$1")" 2>/dev/null | grep -E '^[[:space:]]*state = running' >/dev/null; }

_ld_start() {
  local p i
  p="$(_ld_plist "$1")"
  [ -f "$p" ] || return 0 # localai-sock, localai-ctl: only for the Docker container on Linux
  if _ld_loaded "$1"; then
    _ld_running "$1" || launchctl kickstart "$(_ld_dom)/$(_ld_label "$1")"
    return
  fi
  launchctl enable "$(_ld_dom)/$(_ld_label "$1")"
  # right after a stop launchd may still be busy with the old one
  for i in 1 2 3 4 5; do
    launchctl bootstrap "$(_ld_dom)" "$p" 2>/dev/null && return 0
    _ld_loaded "$1" && return 0
    sleep 1
  done
  launchctl bootstrap "$(_ld_dom)" "$p"
}
_ld_stop() {
  _ld_loaded "$1" || return 0
  launchctl bootout "$(_ld_dom)/$(_ld_label "$1")" 2>/dev/null || true
}

# the verbs localai uses; like systemd, "stop" lasts until the next login or start
systemctl() {
  local verb="" now=0 units=() a u rc=0
  for a in "$@"; do
    case "$a" in
      --now) now=1 ;;
      -*) ;;
      *) if [ -z "$verb" ]; then verb="$a"; else units+=("$a"); fi ;;
    esac
  done
  for u in ${units[@]+"${units[@]}"}; do
    case "$verb" in
      start) _ld_start "$u" || rc=1 ;;
      stop) _ld_stop "$u" ;;
      restart) if _ld_loaded "$u"; then launchctl kickstart -k "$(_ld_dom)/$(_ld_label "$u")" || rc=1; else _ld_start "$u" || rc=1; fi ;;
      enable)
        [ -f "$(_ld_plist "$u")" ] || continue
        launchctl enable "$(_ld_dom)/$(_ld_label "$u")"
        [ "$now" = 0 ] || _ld_start "$u" || rc=1
        ;;
      disable)
        launchctl disable "$(_ld_dom)/$(_ld_label "$u")"
        [ "$now" = 0 ] || _ld_stop "$u"
        ;;
      is-active) if _ld_running "$u"; then echo active; else echo inactive; rc=3; fi ;;
      is-enabled)
        if [ ! -f "$(_ld_plist "$u")" ] ||
          launchctl print-disabled "$(_ld_dom)" 2>/dev/null | grep -E "\"$(_ld_label "$u")\" => (disabled|true)" >/dev/null; then rc=1; fi
        ;;
      status) launchctl print "$(_ld_dom)/$(_ld_label "$u")" 2>/dev/null | grep -E '^[[:space:]]*(state|pid|last exit code|runs) = ' || echo "not loaded: $u" ;;
      cat) [ -f "$(_ld_plist "$u")" ] || rc=1 ;;
    esac
  done
  return "$rc"
}

# journalctl --user [-f] [-b] -u UNIT: the service's log file
journalctl() {
  local unit="" follow=0 log
  while [ $# -gt 0 ]; do
    case "$1" in
      -fu) follow=1 unit="${2:-}"; shift ;;
      -u) unit="${2:-}"; shift ;;
      -f) follow=1 ;;
      -o) shift ;;
    esac
    shift
  done
  log="$LOCALAI_LOGS/$(_ld_name "$unit").log"
  [ -f "$log" ] || { echo "no log yet: $log" >&2; return 1; }
  if [ "$follow" = 1 ]; then tail -n 50 -F "$log"; else tail -n 400 "$log"; fi
}

ram_bytes() { sysctl -n hw.memsize; }

# free -h: total / used / available, and swap (what `localai status` prints)
free() {
  local page
  page="$(sysctl -n hw.pagesize)"
  vm_stat | awk -v page="$page" -v total="$(sysctl -n hw.memsize)" -v swap="$(sysctl -n vm.swapusage)" '
    /^Pages free|^Pages inactive|^Pages speculative|^Pages purgeable/ { gsub(/\./, "", $NF); avail += $NF * page }
    END {
      g = 1073741824; split(swap, s, " ")
      printf "RAM: %.1f GB total, %.1f GB used, %.1f GB available\n", total / g, (total - avail) / g, avail / g
      printf "Swap used: %s\n", s[6]
    }'
}

xdg-open() { open "$@"; }

# localai doctor without a graphics card: is everything there, is the CPU build a fast one
cmd_doctor_darwin() {
  echo "== 1. macOS and CPU"
  echo "  macOS $(sw_vers -productVersion), $(sysctl -n machdep.cpu.brand_string)"
  if sysctl -n machdep.cpu.leaf7_features 2>/dev/null | grep AVX512F >/dev/null; then echo "  AVX-512: yes"; else echo "  AVX-512: no"; fi
  echo "== 2. llama.cpp"
  if ! command -v llama-server >/dev/null 2>&1; then
    warn "llama-server is missing: run arch-local-ai/install.sh again"
  else
    echo "  $(command -v llama-server), build $(llama_build)"
    if port installed ggml 2>/dev/null | grep active | grep '+native' >/dev/null; then
      echo "  ggml built for this CPU (+native)"
    else
      warn "ggml is the general build, without AVX-512: sudo port install ggml -metal +native && sudo port install llama.cpp -metal +native && localai restart"
    fi
  fi
  echo "== 3. services"
  local s
  for s in "$ROUTER" "$FIM" "$STUDIO"; do printf '  %-24s %s\n' "${s%.service}" "$(state "$s")"; done
  echo "== 4. live test: one completion"
  local resp
  if resp="$(curl -fsS --max-time 60 "http://127.0.0.1:$FIM_PORT/infill" -H 'Content-Type: application/json' \
    -d '{"input_prefix":"int sum(const std::vector<int>& v) {\n    int s = 0;\n","input_suffix":"\n    return s;\n}\n","n_predict":24,"cache_prompt":false}' 2>/dev/null)"; then
    printf '%s' "$resp" | jq -r '"  prompt \(.timings.prompt_per_second // 0 | floor) tok/s, generation \(.timings.predicted_per_second // 0 | floor) tok/s",
      "  suggestion: " + ((.content // "") | gsub("\n"; "⏎"))'
  else
    warn "no answer on port $FIM_PORT: localai logs fim"
  fi
  dim "Autocomplete and agents share the CPU here. Too slow? localai start battery (no autocomplete), or the Mac Studio: localai studio"
}
