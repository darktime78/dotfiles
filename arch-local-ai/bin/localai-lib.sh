# shellcheck shell=bash
# Shared helpers for localai, localai-fim, localai-router and install.sh.

# macOS: launchd, bash and GNU tools from MacPorts (localai-darwin.sh)
if [ "$(uname -s)" = Darwin ]; then
  # shellcheck source=localai-darwin.sh
  . "$(dirname "${BASH_SOURCE[0]}")/localai-darwin.sh"
fi

LOCALAI_CONF="${LOCALAI_CONF:-$HOME/.config/localai/localai.conf}"
LOCALAI_TEMPLATE="${LOCALAI_TEMPLATE:-$HOME/.config/localai/models.ini.in}"

if [ -t 2 ]; then
  _c_ok=$'\e[32m' _c_warn=$'\e[33m' _c_err=$'\e[31m' _c_dim=$'\e[2m' _c_off=$'\e[0m'
else
  _c_ok='' _c_warn='' _c_err='' _c_dim='' _c_off=''
fi
info() { printf '%s==>%s %s\n' "$_c_ok" "$_c_off" "$*" >&2; }
warn() { printf '%swarning:%s %s\n' "$_c_warn" "$_c_off" "$*" >&2; }
die() {
  printf '%serror:%s %s\n' "$_c_err" "$_c_off" "$*" >&2
  exit 1
}
dim() { printf '%s%s%s\n' "$_c_dim" "$*" "$_c_off" >&2; }

load_conf() {
  # defaults, overridden by the config file
  MODELS_DIR="$HOME/.local/share/localai/models"
  FIM_PORT=8012 FIM_MODEL="Qwen2.5-Coder-1.5B-Q6_K.gguf" FIM_MODEL_CPU="qwen2.5-coder-0.5b-q8_0.gguf"
  FIM_DEVICE=auto FIM_NGL=auto FIM_CTX=4096 FIM_THREADS=2 FIT_TARGET=192
  ROUTER_PORT=8080 MODELS_MAX=1
  AGENT_MODEL="Qwen3.5-4B-UD-Q4_K_XL.gguf" AGENT_CTX=32768 AGENT_DEVICE=none AGENT_NGL=auto
  CHAT_MODEL="Qwen3.5-9B-UD-Q4_K_XL.gguf" CHAT_CTX=16384 CHAT_DEVICE=none CHAT_NGL=auto
  CODE_MODEL="Qwen3.5-4B-UD-Q4_K_XL.gguf" CODE_CTX=131072 CODE_DEVICE=none CODE_NGL=auto
  LLM_SOCKET="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/localai-sock/llm.sock"
  CTL_SOCKET="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/localai-ctl/ctl.sock"
  THREADS=4 THREADS_BATCH=8 IDLE_SECONDS=1200 CACHE_TYPE=q8_0
  STUDIO_ENABLED=0 STUDIO_URL="" STUDIO_PORT=8090 STUDIO_MODE=auto STUDIO_CHECK_SECONDS=15
  STUDIO_MAP="qwen-agent=coder qwen-chat=assistant qwen-code=coder"
  STUDIO_KEY_FILE="$HOME/.config/localai/studio.key"
  # shellcheck source=/dev/null
  [ -r "$LOCALAI_CONF" ] && . "$LOCALAI_CONF"
  return 0
}

need() { command -v "$1" >/dev/null 2>&1 || die "'$1' not found. Run install.sh first (package: ${2:-$1})"; }

# "Vulkan0<TAB>Intel(R) Iris(R) Plus Graphics (...)" one per line
vk_devices() {
  llama-server --list-devices 2>/dev/null |
    sed -n 's/^[[:space:]]*\(Vulkan[0-9][0-9]*\):[[:space:]]*\(.*\)$/\1\t\2/p'
}

# resolve_device auto|nvidia|intel|none|VulkanN -> a value for --device ("none" = CPU only)
resolve_device() {
  local want="${1:-none}" match=""
  case "$want" in
    none | cpu | "") echo none; return 0 ;;
    Vulkan[0-9]*) echo "$want"; return 0 ;;
    auto | nvidia) match="nvidia|geforce" ;;
    intel) match="intel" ;;
    *) warn "unknown device '$want', using CPU"; echo none; return 0 ;;
  esac
  local dev
  dev="$(vk_devices | grep -iE "$match" | head -n1 | cut -f1)"
  echo "${dev:-none}"
}

ngl_for() { # ngl_for DEVICE NGL
  # 99 / -1 / all mean "every layer", which also switches off llama.cpp's automatic fitting.
  # On a 2 GB MX350 that only works for small models, so treat them as auto (fit what fits).
  if [ "$1" = none ]; then
    echo 0
  else
    case "$2" in 99 | 999 | -1 | all | "") echo auto ;; *) echo "$2" ;; esac
  fi
}

# --------------------------------------------------------------------------- models
# role -> candidate sources "hf-repo<TAB>filename-regex", first available wins
model_candidates() {
  case "$1" in
    fim)
      printf '%s\t%s\n' \
        bartowski/Qwen2.5-Coder-1.5B-GGUF '^Qwen2\.5-Coder-1\.5B-Q6_K\.gguf$' \
        ggml-org/Qwen2.5-Coder-1.5B-Q8_0-GGUF 'q8_0\.gguf$'
      ;;
    fim_cpu)
      printf '%s\t%s\n' ggml-org/Qwen2.5-Coder-0.5B-Q8_0-GGUF 'q8_0\.gguf$'
      ;;
    agent | code)
      printf '%s\t%s\n' \
        unsloth/Qwen3.5-4B-GGUF '^Qwen3\.5-4B-UD-Q4_K_XL\.gguf$' \
        unsloth/Qwen3.5-4B-GGUF '^Qwen3\.5-4B-Q4_K_M\.gguf$'
      ;;
    chat)
      printf '%s\t%s\n' \
        unsloth/Qwen3.5-9B-GGUF '^Qwen3\.5-9B-UD-Q4_K_XL\.gguf$' \
        unsloth/Qwen3.5-9B-GGUF '^Qwen3\.5-9B-Q4_K_M\.gguf$'
      ;;
    *) return 1 ;;
  esac
}

role_var() {
  case "$1" in
    fim) echo FIM_MODEL ;; fim_cpu) echo FIM_MODEL_CPU ;; agent) echo AGENT_MODEL ;; chat) echo CHAT_MODEL ;;
    code) echo CODE_MODEL ;;
  esac
}

hf_find() { # hf_find REPO REGEX -> first matching file name
  curl -fsSL --retry 2 "https://huggingface.co/api/models/$1" 2>/dev/null |
    jq -r --arg re "$2" '[.siblings[]?.rfilename | select(test($re))][0] // empty'
}

# pull_role ROLE: download the model for a role unless the configured file exists.
# Prints the file name actually used (it may differ when a fallback source was used).
pull_role() {
  local role="$1" var file repo re
  var="$(role_var "$role")"
  file="${!var}"
  mkdir -p "$MODELS_DIR"
  if [ -s "$(model_path "$file")" ]; then
    dim "have $file"
    echo "$file"
    return 0
  fi
  while IFS=$'\t' read -r repo re; do
    local found
    found="$(hf_find "$repo" "$re")"
    [ -n "$found" ] || { dim "not in $repo: $re"; continue; }
    if [ -s "$MODELS_DIR/$found" ]; then echo "$found"; return 0; fi
    info "downloading $repo/$found"
    if curl -fL --retry 3 -C - --progress-bar \
      -o "$MODELS_DIR/$found.part" "https://huggingface.co/$repo/resolve/main/$found"; then
      mv "$MODELS_DIR/$found.part" "$MODELS_DIR/$found"
      echo "$found"
      return 0
    fi
    warn "download failed: $repo/$found"
  done < <(model_candidates "$role")
  return 1
}

# escape a value for the right-hand side of sed s|…|…|
sed_esc() { printf '%s' "$1" | sed -e 's/[\\|&]/\\&/g'; }

# set_conf KEY VALUE: rewrite KEY="..." in the user config (appended when it isn't there)
set_conf() {
  # no settings file yet: start one (everything not in it keeps its default)
  if [ ! -e "$LOCALAI_CONF" ]; then
    [ ! -L "$LOCALAI_CONF" ] || rm -f "$LOCALAI_CONF" # a link to nowhere
    mkdir -p "$(dirname "$LOCALAI_CONF")" && : >"$LOCALAI_CONF"
  fi
  [ -w "$LOCALAI_CONF" ] || die "cannot save $1: no write access to $LOCALAI_CONF (sudo chown $(id -un) $LOCALAI_CONF)"
  if grep -q "^$1=" "$LOCALAI_CONF"; then
    sed -i "s|^$1=.*|$1=\"$(sed_esc "$2")\"|" "$LOCALAI_CONF"
  else
    printf '%s="%s"\n' "$1" "$2" >>"$LOCALAI_CONF"
  fi
}

# model_path VALUE: where a *_MODEL setting points
#   file name        -> $MODELS_DIR/file
#   /abs/path.gguf   -> itself (a model anywhere on the disk)
#   ollama:NAME:TAG  -> the GGUF blob of an Ollama model (llama.cpp reads it directly)
model_path() {
  case "$1" in
    /*) printf '%s\n' "$1" ;;
    ollama:*)
      "$(dirname "${BASH_SOURCE[0]}")/localai-models" ollama "${1#ollama:}" 2>/dev/null ||
        printf '%s\n' "/nonexistent/${1}"
      ;;
    *) printf '%s\n' "$MODELS_DIR/$1" ;;
  esac
}

LOCALAI_EXTRA="${LOCALAI_EXTRA:-$HOME/.config/localai/extra-models.ini}"

# ---------------------------------------------------------------------------- sampling
# Settings per model family: ~/.config/localai/sampling.conf (config/sampling.conf).
# *_SAMPLING in localai.conf (and `sampling =` of own models): auto (default: by family),
# a profile name, template (models.ini.in's Qwen values), or "temp=0.2 top-k=40 …".
LOCALAI_SAMPLING="${LOCALAI_SAMPLING:-$HOME/.config/localai/sampling.conf}"
SAMPLING_KEYS="temp top-p top-k min-p presence-penalty repeat-penalty"

_trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  printf '%s' "${s%"${s##*[![:space:]]}"}"
}

sampling_table() { # profile lines "name | pattern | settings | note"
  if [ -r "$LOCALAI_SAMPLING" ]; then
    grep -vE '^[[:space:]]*(#|$)' "$LOCALAI_SAMPLING"
  else # no file (yet): Qwen as before, generic for the rest
    printf '%s\n' 'qwen | qwen | template temp=0.7 top-p=0.8 top-k=20 |' \
      'default | . | temp=0.7 top-p=0.95 top-k=40 min-p=0.05 |'
  fi
}

# model_family PATH: "architecture name filename" in lower case (what patterns are tested on)
model_family() {
  local meta
  meta="$("$(dirname "${BASH_SOURCE[0]}")/localai-models" family "$1" 2>/dev/null | tr '\t' ' ')"
  printf '%s %s\n' "$meta" "$(basename "$1")" | tr '[:upper:]' '[:lower:]'
}

# sampling_profile VALUE PATH: "name|settings|note" for a *_SAMPLING value and a model file
sampling_profile() {
  local value="${1:-auto}" path="${2:-}" fam="" name pat set note
  case "$value" in
    template) echo "template|template|"; return ;;
    *=*) echo "custom|$value|"; return ;;
  esac
  [ "$value" = auto ] && fam="$(model_family "$path")"
  while IFS='|' read -r name pat set note; do
    name="$(_trim "$name")" pat="$(_trim "$pat")"
    if [ "$value" = auto ]; then
      [[ "$fam" =~ $pat ]] || continue
    else
      [ "$name" = "$value" ] || continue
    fi
    echo "$name|$(_trim "$set")|$(_trim "$note")"
    return
  done < <(sampling_table)
  if [ "$value" = auto ]; then echo "template|template|"; else echo "unknown|template|no profile \"$value\" in $LOCALAI_SAMPLING"; fi
}

# sampling_lines SETTINGS [role|own]: "key = value" for every sampling key. For a role,
# "template" prints nothing (models.ini.in's values stay); for own models its values count.
sampling_lines() {
  local set="$1" ctx="${2:-role}" w k
  declare -A v=([temp]=0.8 [top-p]=1.0 [top-k]=0 [min-p]=0.0 [presence-penalty]=0.0 [repeat-penalty]=1.0)
  if [ "$ctx" = role ] && [[ " $set " == *" template "* ]]; then return 0; fi
  for w in $set; do
    case "$w" in
      *=*) k="${w%%=*}"; [ -n "${v[$k]+x}" ] && v[$k]="${w#*=}" ;;
    esac
  done
  for k in $SAMPLING_KEYS; do echo "$k = ${v[$k]}"; done
}

# sampling_build SETTINGS: the llama.cpp build the profile needs (empty: any)
sampling_build() { local w; for w in $1; do case "$w" in build=*) echo "${w#build=}" ;; esac; done; }

# "version: 8123 (…)" before llama.cpp 1.0, "version: 1.2.0 (build 13368, commit …)" since then
llama_build() {
  llama-server --version 2>&1 |
    sed -n -e 's/^version: .*(build \([0-9][0-9]*\).*/\1/p' -e 's/^version: \([0-9][0-9]*\) .*/\1/p' | head -n1
}

health() { # health PORT -> 0 when /health answers 200
  [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 2 "http://127.0.0.1:$1/health" 2>/dev/null)" = 200 ]
}
