{
  description = "rea-pack: Nix pack for rea-agents (REA reverse-engineering CLI/MCP server)";

  inputs = {
    nixpkgs.url     = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    import-tree.url = "github:denful/import-tree";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs:
    inputs.flake-parts.lib.mkFlake { inherit inputs; } {
      # Linux only: the tarball's Mach-O/PE artifacts are not a target.
      systems = [ "x86_64-linux" "aarch64-linux" ];
      imports = [ (inputs.import-tree ./modules) ];
    };
}
