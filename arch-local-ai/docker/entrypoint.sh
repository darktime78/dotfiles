#!/usr/bin/env bash
# Inside the offline container:
#   1. forward 127.0.0.1:8080 to the host's Unix socket (the only way out)
#   2. seed Claude Code settings on first run
#   3. run the command (default: claude), or `check` to prove the isolation
set -euo pipefail

SOCK="${LLM_SOCKET_IN:-/run/localai/llm.sock}"
PORT=8080

red() { printf '\e[31m%s\e[0m\n' "$*"; }
green() { printf '\e[32m%s\e[0m\n' "$*"; }

if [ ! -S "$SOCK" ]; then
  red "No model socket at $SOCK."
  echo "On the host run:  systemctl --user start localai-router localai-sock   (or: localai start)"
  exit 1
fi

socat "TCP-LISTEN:$PORT,bind=127.0.0.1,fork,reuseaddr" "UNIX-CONNECT:$SOCK" &
for _ in $(seq 1 50); do
  curl -fs --max-time 1 "http://127.0.0.1:$PORT/health" >/dev/null 2>&1 && break
  sleep 0.2
done

# first run: settings + onboarding state into the persistent config volume
mkdir -p "$CLAUDE_CONFIG_DIR"
[ -e "$CLAUDE_CONFIG_DIR/settings.json" ] || cp /opt/claude-defaults/settings.json "$CLAUDE_CONFIG_DIR/settings.json"
[ -e "$CLAUDE_CONFIG_DIR/.claude.json" ] || cp /opt/claude-defaults/claude.json "$CLAUDE_CONFIG_DIR/.claude.json"

check() {
  local fail=0
  echo "== network interfaces (expect only lo)"
  ip -brief link 2>/dev/null || cat /proc/net/dev
  if ip -brief link 2>/dev/null | grep -qv '^lo '; then red "FAIL: a non-loopback interface exists"; fail=1; else green "ok"; fi

  echo "== routes (expect none)"
  if [ -n "$(ip route 2>/dev/null)" ]; then ip route; red "FAIL: there is a route"; fail=1; else green "ok: no routes"; fi

  echo "== DNS lookup of api.anthropic.com (expect failure)"
  if getent hosts api.anthropic.com >/dev/null 2>&1; then red "FAIL: DNS works"; fail=1; else green "ok: no DNS"; fi

  echo "== HTTPS to 1.1.1.1 and api.anthropic.com (expect failure)"
  if curl -s --max-time 5 -o /dev/null https://1.1.1.1 || curl -s --max-time 5 -o /dev/null https://api.anthropic.com; then
    red "FAIL: reached the internet"; fail=1
  else
    green "ok: no internet"
  fi

  echo "== local model through the socket"
  if curl -fsS --max-time 3 "http://127.0.0.1:$PORT/health"; then echo; green "ok: router reachable"; else red "FAIL: router not reachable"; fail=1; fi

  echo "== Anthropic Messages API on the local model (loads qwen-code: can take a minute)"
  if out="$(curl -fsS --max-time 600 "http://127.0.0.1:$PORT/v1/messages" \
    -H 'content-type: application/json' -H 'anthropic-version: 2023-06-01' -H 'x-api-key: local' \
    -d '{"model":"qwen-code","max_tokens":24,"messages":[{"role":"user","content":"Reply with the single word: pong"}]}')"; then
    echo "$out" | jq -r '.content[0].text // .' 2>/dev/null || echo "$out"
    green "ok: /v1/messages answers"
  else
    red "FAIL: /v1/messages (update llama-cpp: the Anthropic API needs a 2026 build)"; fail=1
  fi
  [ $fail -eq 0 ] && green "ALL CHECKS PASSED" || red "SOME CHECKS FAILED"
  return $fail
}

case "${1:-claude}" in
  check) check ;;
  *) exec "$@" ;;
esac
