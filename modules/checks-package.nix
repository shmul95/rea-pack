{ ... }: {
  perSystem = { pkgs, self', ... }: let
    rea = self'.packages.rea;
    jar = self'.packages.rea-jadx-mcp-jar;
    expectedVersion = rea.version;
  in {
    checks.rea-package = pkgs.runCommand "rea-package-check" {
      nativeBuildInputs = [ pkgs.nodejs_22 pkgs.binutils pkgs.gnugrep pkgs.findutils pkgs.jq ];
    } ''
      export HOME=$TMPDIR/home; mkdir -p $HOME
      root=${rea}/lib/node_modules/rea-agents

      # (a) version
      test "$(${rea}/bin/rea --version)" = "${expectedVersion}"
      test "$(${rea}/bin/rea --version)" = "$(jq -r .version $root/package.json)"

      # (b) skill, notices, license, alias
      test -f ${rea}/share/rea/skills/reverse-engineer-anything/SKILL.md
      test -f ${rea}/share/doc/rea-agents/THIRD_PARTY_NOTICES.md
      test -f ${rea}/share/doc/rea-agents/LICENSE
      test -x ${rea}/bin/rea-agents
      test "$(${rea}/bin/rea-agents --version)" = "${expectedVersion}"

      # (c) wrapped node satisfies engines.node (22.x floor 22.23.4)
      nv=$(${rea.nodejs}/bin/node -p process.versions.node)
      echo "engines.node: $(jq -r .engines.node $root/package.json); wrapped node: $nv"
      ${rea.nodejs}/bin/node -e '
        const [a,b,c]=process.versions.node.split(".").map(Number);
        if (a===22 && (b<23 || (b===23 && c<4))) { console.error("node too old: "+process.versions.node); process.exit(1); }
      '

      # (d) every .node is host-arch and dlopens (pty + lzma must succeed)
      case "$(uname -m)" in
        x86_64) want="Advanced Micro Devices X86-64" ;;
        aarch64) want="AArch64" ;;
        *) echo "unsupported arch"; exit 1 ;;
      esac
      count=0
      for f in $(find ${rea}/lib -name '*.node'); do
        readelf -h "$f" | grep -q "Machine:.*$want" || { echo "foreign ELF: $f"; exit 1; }
        ${rea.nodejs}/bin/node -e '
          const m={exports:{}}; process.dlopen(m, process.argv[1]);
        ' "$f" || { echo "dlopen failed: $f"; exit 1; }
        count=$((count+1))
      done
      test "$count" -ge 2
      find ${rea}/lib -name 'pty.node' | grep -q .
      find ${rea}/lib -name 'lzma*.node' | grep -q .

      # (e) no leaked Nix build dir. A bare '/build/' or $NIX_BUILD_TOP grep is
      # forbidden: NIX_BUILD_TOP is /build and upstream JS legitimately contains
      # strings like /build/rea-windows-x64.node.
      if grep -rIlE '/build/(package|source)([^A-Za-z]|$)' ${rea}; then
        echo "build dir leaked"; exit 1
      fi

      # (f) MCP handshake, no network, empty PATH
      node ${../tests/mcp-probe.mjs} ${rea}/bin/rea $HOME ${expectedVersion}

      # (g) REA wrote nothing to HOME
      test -z "$(ls -A $HOME)"

      echo ok > $out
    '';

    checks.rea-jadx-pin = pkgs.runCommand "rea-jadx-pin-check" {
      nativeBuildInputs = [ pkgs.gnused pkgs.coreutils ];
    } ''
      js=${rea}/lib/node_modules/rea-agents/dist/android/JadxRelease.js
      sha=$(sed -n 's/.*sha256: *"\([0-9a-f]\{64\}\)".*/\1/p' $js | head -1)
      ver=$(sed -n 's/.*version: *"\([^"]*\)".*/\1/p' $js | head -1)
      url=$(sed -n 's/.*url: *"\([^"]*\)".*/\1/p' $js | head -1)
      echo "pin: version=$ver sha256=$sha"
      test -n "$sha"; test -n "$ver"; test -n "$url"
      jarfile=$(echo ${jar}/share/rea/*.jar)
      test "$(sha256sum "$jarfile" | cut -d' ' -f1)" = "$sha"
      test "${jar.version}" = "$ver"
      test "$(basename "$jarfile")" = "${jar.jarName}"
      want="https://github.com/1013503897/jadx-headless-mcp/releases/download/v$ver/jadx-headless-mcp-$ver-all.jar"
      test "$url" = "$want"
      test "$(head -c2 "$jarfile")" = "PK"
      echo ok > $out
    '';
  };
}
