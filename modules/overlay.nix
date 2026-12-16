{ self, ... }: {
  flake.overlays.default = final: prev: {
    inherit (self.packages.${final.stdenv.hostPlatform.system}) rea rea-jadx-mcp-jar rea-mcp-config;
  };
}
