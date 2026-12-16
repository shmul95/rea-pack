#!/usr/bin/env bash
# Bump rea-agents in modules/packages/rea.nix (version + sha512 hash) and the
# jadx-headless-mcp jar pin in modules/packages/rea-jadx-mcp-jar.nix (version +
# sha256 hash), re-derived from the NEW tarball's dist/android/JadxRelease.js.
# Run from repo root. Does NOT build, commit or tag: the workflow does that.
#
# Env: REA_NIX_FILE (default modules/packages/rea.nix)
#      REA_JAR_NIX_FILE (default modules/packages/rea-jadx-mcp-jar.nix)
#      NPM_BIN (default npm)
# Flags: --dry-run  stop after the version comparison, never write
set -euo pipefail

dry=0
[ "${1:-}" = "--dry-run" ] && dry=1

file=${REA_NIX_FILE:-modules/packages/rea.nix}
jarfile=${REA_JAR_NIX_FILE:-modules/packages/rea-jadx-mcp-jar.nix}
npm_bin=${NPM_BIN:-npm}

semver='^[0-9]+\.[0-9]+\.[0-9]+$'

current=$(sed -nE 's/^ *version = "([^"]+)";.*/\1/p' "$file" | head -n1)
[ -n "$current" ] || { echo "cannot read current version from $file" >&2; exit 1; }

have_npm=0
command -v "$npm_bin" >/dev/null 2>&1 && have_npm=1

if [ "$have_npm" = 1 ]; then
  latest=$("$npm_bin" view rea-agents version)
else
  latest=$(curl -fsS https://registry.npmjs.org/rea-agents/latest | jq -r .version)
fi

if ! [[ $latest =~ $semver ]]; then
  echo "refusing unexpected registry version: $latest" >&2
  exit 1
fi

newest=$(printf '%s\n%s\n' "$current" "$latest" | sort -V | tail -n1)
if [ "$latest" = "$current" ] || [ "$newest" != "$latest" ]; then
  echo "up to date $current"
  exit 0
fi

if [ "$dry" = 1 ]; then
  echo "would bump $current -> $latest"
  exit 0
fi

work=$(mktemp -d)
cp -p "$file" "$work/rea.nix"
cp -p "$jarfile" "$work/jar.nix"

restore() {
  cp -p "$work/rea.nix" "$file"
  cp -p "$work/jar.nix" "$jarfile"
  rm -rf "$work"
}
fail() { echo "$1" >&2; restore; exit 1; }

if [ "$have_npm" = 1 ]; then
  integrity=$("$npm_bin" view "rea-agents@${latest}" dist.integrity) || fail "cannot read registry integrity"
else
  integrity=$(curl -fsS "https://registry.npmjs.org/rea-agents/${latest}" | jq -r .dist.integrity) \
    || fail "cannot read registry integrity"
fi
[[ $integrity =~ ^sha512-[A-Za-z0-9+/]+=*$ ]] || fail "bad registry integrity: $integrity"

url="https://registry.npmjs.org/rea-agents/-/rea-agents-${latest}.tgz"
pre=$(nix store prefetch-file --json --hash-type sha512 "$url") || fail "tarball prefetch failed"
tgz_hash=$(printf '%s' "$pre" | jq -r .hash)
tgz_path=$(printf '%s' "$pre" | jq -r .storePath)
[ "$tgz_hash" = "$integrity" ] || fail "registry integrity does not match prefetched tarball hash"

sed -i -E "s/^( *version = \")[^\"]+(\";)/\1$latest\2/" "$file"
sed -i -E "0,/^( *hash = \")sha512-[^\"]*(\";)/s||\1$tgz_hash\2|" "$file"

meta=$(tar -xzOf "$tgz_path" package/dist/android/JadxRelease.js) || fail "cannot read JadxRelease.js"
jver=$(printf '%s\n' "$meta" | sed -nE 's/^ *version: "([^"]*)",?$/\1/p' | head -n1)
jhex=$(printf '%s\n' "$meta" | sed -nE 's/^ *sha256: "([^"]*)",?$/\1/p' | head -n1)
jurl=$(printf '%s\n' "$meta" | sed -nE 's/^ *url: "([^"]*)",?$/\1/p' | head -n1)

[[ $jver =~ $semver ]] || fail "bad jar version: $jver"
[[ $jhex =~ ^[0-9a-f]{64}$ ]] || fail "bad jar sha256: $jhex"
want="https://github.com/1013503897/jadx-headless-mcp/releases/download/v${jver}/jadx-headless-mcp-${jver}-all.jar"
[ "$jurl" = "$want" ] || fail "jar url outside the allowed prefix: $jurl"

sri=$(nix hash convert --hash-algo sha256 --to sri "$jhex") || fail "hash convert failed"
[[ $sri =~ ^sha256-[A-Za-z0-9+/]+=*$ ]] || fail "bad converted hash: $sri"
jpre=$(nix store prefetch-file --json --hash-type sha256 "$jurl") || fail "jar prefetch failed"
jhash=$(printf '%s' "$jpre" | jq -r .hash)
[ "$jhash" = "$sri" ] || fail "jar prefetch hash differs from JadxRelease.js sha256"

sed -i -E "s/^( *version = \")[^\"]+(\";)/\1$jver\2/" "$jarfile"
sed -i -E "0,/^( *hash = \")sha256-[^\"]*(\";)/s||\1$sri\2|" "$jarfile"

engines=$(tar -xzOf "$tgz_path" package/package.json | jq -r .engines.node 2>/dev/null || echo unknown)
echo "engines.node: $engines" >&2

rm -rf "$work"
echo "bumped $current -> $latest"
