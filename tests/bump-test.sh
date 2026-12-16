#!/usr/bin/env bash
# shellcheck disable=SC2015
# Stubbed tests for scripts/bump.sh (no real nix for the bump itself) plus one
# non-writing assertion against the real 7.1.0 tarball. Run from repo root.
# Needs: jq, tar (gnutar), sha256sum.
set -euo pipefail
root=$(pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0
ok()   { echo "ok: $1"; }
bad()  { echo "FAIL: $1" >&2; fails=$((fails + 1)); }
real_nix=$(command -v nix || true)

# --- fixture tarballs -------------------------------------------------------
mkfix() { # name url-override
  local name=$1 url=$2 d="$tmp/fix-$1"
  mkdir -p "$d/package/dist/android"
  echo "stub jar" > "$d/jar"
  local hex; hex=$(sha256sum "$d/jar" | cut -d' ' -f1)
  cat > "$d/package/dist/android/JadxRelease.js" <<EOF
export const JADX_RELEASE = Object.freeze({
    version: "1.2.3",
    revision: "abc",
    sha256: "$hex",
    url: "$url",
});
EOF
  echo '{"name":"rea-agents","engines":{"node":"^22.0.0"}}' > "$d/package/package.json"
  tar -czf "$tmp/$name.tgz" -C "$d" package
  echo "$hex" > "$tmp/$name.hex"
}
good_url="https://github.com/1013503897/jadx-headless-mcp/releases/download/v1.2.3/jadx-headless-mcp-1.2.3-all.jar"
mkfix good "$good_url"
mkfix badurl "https://example.com/evil/jadx-headless-mcp-1.2.3-all.jar"

mkdir -p "$tmp/bin"
cat > "$tmp/bin/npm" <<'S'
#!/usr/bin/env bash
case "$*" in
  "view rea-agents version") echo "$STUB_VERSION" ;;
  "view rea-agents@"*" dist.integrity") echo "$STUB_INTEGRITY" ;;
  *) echo "unexpected npm call: $*" >&2; exit 2 ;;
esac
S
cat > "$tmp/bin/nix" <<'S'
#!/usr/bin/env bash
case "$1 $2" in
  "store prefetch-file")
    url=${*: -1}
    case $url in
      https://registry.npmjs.org/*.tgz)
        printf '{"hash":"%s","storePath":"%s"}\n' "$STUB_TGZ_HASH" "$STUB_TGZ" ;;
      https://github.com/*.jar)
        printf '{"hash":"%s","storePath":"/nonexistent"}\n' "$STUB_JAR_HASH" ;;
      *) echo "unexpected url $url" >&2; exit 2 ;;
    esac ;;
  "hash convert") echo "$STUB_SRI" ;;
  *) echo "unexpected nix call: $*" >&2; exit 2 ;;
esac
S
chmod +x "$tmp/bin/"*

integ='sha512-STUBINTEGRITY+/abc=='
sri='sha256-STUBJARSRI='

setup() {
  rm -rf "$tmp/w"; mkdir -p "$tmp/w"
  cp "$root/modules/packages/rea.nix" "$tmp/w/rea.nix"
  cp "$root/modules/packages/rea-jadx-mcp-jar.nix" "$tmp/w/jar.nix"
  cp "$tmp/w/rea.nix" "$tmp/orig-rea.nix"
  cp "$tmp/w/jar.nix" "$tmp/orig-jar.nix"
}
untouched() { cmp -s "$tmp/w/rea.nix" "$tmp/orig-rea.nix" && cmp -s "$tmp/w/jar.nix" "$tmp/orig-jar.nix"; }
run() { # env set by caller
  ( cd "$tmp/w" && PATH="$tmp/bin:$PATH" REA_NIX_FILE="$tmp/w/rea.nix" REA_JAR_NIX_FILE="$tmp/w/jar.nix" \
      NPM_BIN=npm STUB_INTEGRITY="${STUB_INTEGRITY:-$integ}" STUB_TGZ_HASH="${STUB_TGZ_HASH:-$integ}" \
      STUB_TGZ="${STUB_TGZ:-$tmp/good.tgz}" STUB_JAR_HASH="${STUB_JAR_HASH:-$sri}" STUB_SRI="$sri" \
      "$root/scripts/bump.sh" "$@" )
}
cur=$(sed -nE 's/^ *version = "([^"]+)";.*/\1/p' "$root/modules/packages/rea.nix" | head -n1)

# same version
setup
out=$(STUB_VERSION=$cur run) && rc=0 || rc=$?
[ "$rc" = 0 ] && [ "$out" = "up to date $cur" ] && untouched && ok same-version || bad "same-version ($out)"

# newer
setup
out=$(STUB_VERSION=9.9.9 run) && rc=0 || rc=$?
{ [ "$rc" = 0 ] && [ "$out" = "bumped $cur -> 9.9.9" ] \
  && grep -qF 'version = "9.9.9";' "$tmp/w/rea.nix" \
  && grep -qF "hash = \"$integ\";" "$tmp/w/rea.nix" \
  && grep -qF 'version = "1.2.3";' "$tmp/w/jar.nix" \
  && grep -qF "hash = \"$sri\";" "$tmp/w/jar.nix"; } && ok newer || bad "newer ($out)"

# registry integrity differs from prefetched hash
setup
STUB_VERSION=9.9.9 STUB_INTEGRITY='sha512-OTHER==' run >/dev/null 2>&1 && rc=0 || rc=$?
{ [ "$rc" = 1 ] && untouched; } && ok integrity-mismatch-restores || bad integrity-mismatch

# jar url outside the allowed prefix
setup
STUB_VERSION=9.9.9 STUB_TGZ="$tmp/badurl.tgz" run >/dev/null 2>&1 && rc=0 || rc=$?
{ [ "$rc" = 1 ] && untouched; } && ok bad-jar-url-restores || bad bad-jar-url

# jar prefetch hash differs from JadxRelease.js sha256
setup
STUB_VERSION=9.9.9 STUB_JAR_HASH='sha256-WRONG=' run >/dev/null 2>&1 && rc=0 || rc=$?
{ [ "$rc" = 1 ] && untouched; } && ok jar-hash-mismatch-restores || bad jar-hash-mismatch

# dry-run with newer never writes
setup
out=$(STUB_VERSION=9.9.9 run --dry-run) && rc=0 || rc=$?
{ [ "$rc" = 0 ] && [ "$out" = "would bump $cur -> 9.9.9" ] && untouched; } && ok dry-run || bad "dry-run ($out)"

# no downgrade
setup
out=$(STUB_VERSION=0.0.1 run) && rc=0 || rc=$?
{ [ "$rc" = 0 ] && [ "$out" = "up to date $cur" ] && untouched; } && ok no-downgrade || bad "no-downgrade ($out)"

# malformed versions
for v in '9.9.9; rm -rf x' '1.0'; do
  setup
  STUB_VERSION=$v run >/dev/null 2>&1 && rc=0 || rc=$?
  { [ "$rc" = 1 ] && untouched; } && ok "malformed-version '$v'" || bad "malformed-version '$v'"
done

# real 7.1.0 tarball: hex -> SRI with the real nix (never writes into the repo)
if [ -z "$real_nix" ]; then
  echo "skip: real nix not available"
elif curl -fsS -o "$tmp/real.tgz" https://registry.npmjs.org/rea-agents/-/rea-agents-7.1.0.tgz 2>/dev/null; then
  hex=$(tar -xzOf "$tmp/real.tgz" package/dist/android/JadxRelease.js \
    | sed -nE 's/^ *sha256: "([0-9a-f]{64})",?$/\1/p' | head -n1)
  got=$("$real_nix" hash convert --hash-algo sha256 --to sri "$hex" 2>/dev/null || true)
  [ "$got" = "sha256-S5oBwjhFwSPCF4QBgtK18sJqfKIN7D0IgQsxD8gKI3I=" ] \
    && ok real-tarball-hex-to-sri || bad "real-tarball-hex-to-sri ($got)"
else
  echo "skip: offline, real tarball assertion not run"
fi

[ "$fails" = 0 ] || { echo "$fails failure(s)" >&2; exit 1; }
echo "all bump tests passed"
