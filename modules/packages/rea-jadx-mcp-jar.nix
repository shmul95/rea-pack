{ ... }: {
  perSystem = { pkgs, ... }: let
    version = "0.8.0";
    jar = pkgs.fetchurl {
      url  = "https://github.com/1013503897/jadx-headless-mcp/releases/download/v${version}/jadx-headless-mcp-${version}-all.jar";
      hash = "sha256-S5oBwjhFwSPCF4QBgtK18sJqfKIN7D0IgQsxD8gKI3I=";
    };
  in {
    packages.rea-jadx-mcp-jar = pkgs.runCommand "rea-jadx-mcp-jar-${version}" {
      meta = { license = pkgs.lib.licenses.asl20; description = "jadx-headless-mcp engine jar REA drives for Android analysis"; };
      passthru = { inherit version; jarName = "jadx-headless-mcp-${version}-all.jar"; };
    } ''
      mkdir -p $out/share/rea
      cp ${jar} $out/share/rea/jadx-headless-mcp-${version}-all.jar
    '';
  };
}
