{ ... }: {
  perSystem = { pkgs, ... }: let
    lib = pkgs.lib;
    version = "7.1.0";
    src = pkgs.fetchurl {
      url  = "https://registry.npmjs.org/rea-agents/-/rea-agents-${version}.tgz";
      hash = "sha512-hUVnKHWF5V2E6S8qFzNsCb80Zy4agVynuv1+4ZzHV0Wt8vVZx2M3OESjrOKORLi5fPYysCnWhAoz4mh+obBkFg==";
    };
    foreign = if pkgs.stdenv.hostPlatform.isAarch64 then "x64" else "arm64";
    nodejs = pkgs.nodejs_22;
  in {
    packages.rea = pkgs.stdenv.mkDerivation {
      pname = "rea-agents";
      inherit version src;
      sourceRoot = "package";
      nativeBuildInputs = [ pkgs.autoPatchelfHook pkgs.makeWrapper ];
      buildInputs = [ pkgs.stdenv.cc.cc.lib ];
      dontConfigure = true;
      dontBuild = true;
      dontStrip = true;
      installPhase = ''
        runHook preInstall
        root=$out/lib/node_modules/rea-agents
        mkdir -p $root $out/bin $out/share/rea/skills $out/share/doc/rea-agents
        cp -r . $root/

        # Drop every artifact that is not a host-arch glibc Linux build.
        # Only directories under node_modules are matched (never dist/*).
        find "$root/node_modules" -depth -type d \
          \( -name '*-darwin-*' -o -name '*-win32-*' -o -name '*-musl' -o -name '*linux-${foreign}*' \) \
          -print -exec rm -rf {} + | sed 's/^/pruned: /'
        rm -rf "$root/native/windows"
        echo "pruned: native/windows"

        makeWrapper ${nodejs}/bin/node $out/bin/rea --add-flags "$root/scripts/rea.mjs"
        ln -s rea $out/bin/rea-agents
        ln -s ../../../lib/node_modules/rea-agents/skills/reverse-engineer-anything $out/share/rea/skills/reverse-engineer-anything
        cp THIRD_PARTY_NOTICES.md LICENSE DISCLAIMER.md $out/share/doc/rea-agents/
        runHook postInstall
      '';
      passthru = { inherit nodejs; skillPath = "share/rea/skills/reverse-engineer-anything"; };
      meta = {
        description = "REA reverse-engineering CLI and MCP server (rea-agents)";
        homepage = "https://rea.tools";
        license = lib.licenses.mit;
        platforms = [ "x86_64-linux" "aarch64-linux" ];
        mainProgram = "rea";
      };
    };
  };
}
