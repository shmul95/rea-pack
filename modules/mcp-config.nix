{ self, ... }: {
  # Pure data: the attrset, so checks and the HM module can inspect it without realising the file.
  flake.lib.reaMcpServers = { rea, env ? { } }: {
    mcpServers.rea = {
      command = "${rea}/bin/rea";
      args = [ "mcp" ];
    } // (if env == { } then { } else { inherit env; });
  };
  flake.lib.mkReaMcpConfig = { pkgs, rea, env ? { } }:
    pkgs.writeText "rea-mcp.json" (builtins.toJSON (self.lib.reaMcpServers { inherit rea env; }));
  perSystem = { pkgs, self', ... }: {
    packages.rea-mcp-config = self.lib.mkReaMcpConfig { inherit pkgs; rea = self'.packages.rea; };
  };
}
