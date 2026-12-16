#!/usr/bin/env bash
# Real-claude coexistence probe: both a rea config and a second server are loaded via
# --mcp-config (never strict), in a temp HOME. The system init event precedes any API call,
# so no auth/network is needed. Skips when claude is absent.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
claude_bin=${CLAUDE_BIN:-claude}

if ! command -v "$claude_bin" >/dev/null 2>&1; then
  echo "SKIP: claude not found"
  exit 0
fi

rea_cfg=${REA_MCP_CONFIG:-$(cd "$root" && nix build .#rea-mcp-config --no-link --print-out-paths)}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

settings="$HOME/.claude/settings.json"
before=none
if [ -f "$settings" ]; then before=$(sha256sum "$settings" | cut -d' ' -f1); fi

# second server: same rea binary under another name so it actually starts
jq '.mcpServers | {mcpServers: {"shmulsidian-stub": .rea}}' "$rea_cfg" > "$tmp/other.json"

mkdir -p "$tmp/home/.claude"
(
  cd "$tmp"
  HOME="$tmp/home" CLAUDE_CONFIG_DIR="$tmp/home/.claude" \
    timeout 60 "$claude_bin" -p hi --mcp-config "$rea_cfg" "$tmp/other.json" \
    --output-format stream-json --verbose --max-turns 1 2>/dev/null | head -n1 > "$tmp/init.json"
) || true

if [ ! -s "$tmp/init.json" ]; then
  echo "FAIL: no init event emitted by claude" >&2
  exit 1
fi

jq -e '.type=="system" and .subtype=="init"' "$tmp/init.json" >/dev/null \
  || { echo "FAIL: first event is not system/init" >&2; exit 1; }
jq -e '[.mcp_servers[].name] | contains(["rea","shmulsidian-stub"])' "$tmp/init.json" >/dev/null \
  || { echo "FAIL: both servers not listed" >&2; exit 1; }
jq -e '([.mcp_servers[]|select(.name=="rea")][0].status)=="connected"' "$tmp/init.json" >/dev/null \
  || { echo "FAIL: rea not connected" >&2; exit 1; }
ntools=$(jq '[.tools[]|select(startswith("mcp__rea__"))]|length' "$tmp/init.json")
if [ "$ntools" -lt 200 ]; then
  echo "FAIL: only $ntools mcp__rea__ tools" >&2
  exit 1
fi

after=none
if [ -f "$settings" ]; then after=$(sha256sum "$settings" | cut -d' ' -f1); fi
if [ "$before" != "$after" ]; then
  echo "FAIL: real settings.json changed" >&2
  exit 1
fi

statuses=$(jq -r '[.mcp_servers[] | "\(.name)=\(.status)"] | join(" ")' "$tmp/init.json")
echo "servers: $statuses; mcp__rea__ tools: $ntools; settings hash unchanged"
echo OK
