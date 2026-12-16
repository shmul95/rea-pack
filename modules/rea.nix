{ self, ... }: {
  flake.homeManagerModules.default = { config, lib, pkgs, ... }:
    with lib;
    let
      cfg = config.programs.rea;
      sys = pkgs.stdenv.hostPlatform.system;

      # Floors. See dist/ghidra/GhidraReleasePolicy.js in rea-agents: REA 7.1.0
      # admits only Ghidra 12.x with minor >= 2 (SUPPORTED_GHIDRA_VERSION = "12.2",
      # ADMITTED_GHIDRA_MINOR_FLOOR = 2). A REA bump that raises them is a one-line edit here.
      ghidraFloor = "12.1";    # hard assertion (roadmap criterion)
      ghidraReaFloor = "12.2"; # warning: REA's real admitted floor
      javaFloor = "25";        # Ghidra application.java.min

      anyEngine = cfg.ghidra.enable || cfg.android.enable;
      javaPkg = if cfg.android.enable then cfg.android.package else cfg.ghidra.javaPackage;
      javaHome = "${javaPkg.home or javaPkg}";

      engineEnv =
        optionalAttrs anyEngine { JAVA_HOME = javaHome; }
        // optionalAttrs cfg.ghidra.enable { GHIDRA_INSTALL_DIR = cfg.ghidra.installDir; }
        // optionalAttrs cfg.android.enable {
          REA_JADX_MCP_JAR = "${cfg.android.jadxJar}/share/rea/${cfg.android.jadxJar.passthru.jarName}";
        };

      mcpData = self.lib.reaMcpServers { rea = cfg.package; env = engineEnv; };
    in {
      options.programs.rea = {
        enable = mkEnableOption "REA (rea-agents) reverse-engineering skill and CLI";
        package = mkOption {
          type = types.package;
          default = self.packages.${sys}.rea;
          defaultText = literalExpression "inputs.rea-pack.packages.\${system}.rea";
          description = "The rea-agents package.";
        };
        configDir = mkOption {
          type = types.str;
          default = ".claude";
          description = "Agent config directory relative to the home directory; the skill is linked under it.";
        };
        mcpConfigFile = mkOption {
          type = types.path;
          readOnly = true;
          description = "Store path of an MCP config JSON with the rea server (for `claude --mcp-config`). Defined even when disabled.";
        };
        mcpConfigData = mkOption {
          type = types.attrs;
          readOnly = true;
          internal = true;
          description = "The pure data behind mcpConfigFile.";
        };
        ghidra = {
          enable = mkEnableOption "Ghidra provider (adds Ghidra and a JDK, sets GHIDRA_INSTALL_DIR and JAVA_HOME)";
          package = mkOption {
            type = types.package;
            default = pkgs.ghidra;
            defaultText = literalExpression "pkgs.ghidra";
            description = "Ghidra package; version must be at least ${ghidraFloor} (REA 7.1.0 admits only >= ${ghidraReaFloor}).";
          };
          javaPackage = mkOption {
            type = types.package;
            default = pkgs.jdk25;
            defaultText = literalExpression "pkgs.jdk25";
            description = "JDK for Ghidra; must be at least ${javaFloor}.";
          };
          installDir = mkOption {
            type = types.str;
            readOnly = true;
            default = "${cfg.ghidra.package}/lib/ghidra";
            description = "Ghidra install root passed as GHIDRA_INSTALL_DIR.";
          };
        };
        android = {
          enable = mkEnableOption "Android (JADX) provider (adds a JDK, sets JAVA_HOME and REA_JADX_MCP_JAR)";
          package = mkOption {
            type = types.package;
            default = pkgs.jdk25;
            defaultText = literalExpression "pkgs.jdk25";
            description = "Full JDK used for JAVA_HOME (jdk25 also satisfies Ghidra's Java floor).";
          };
          jadxJar = mkOption {
            type = types.package;
            default = self.packages.${sys}.rea-jadx-mcp-jar;
            defaultText = literalExpression "inputs.rea-pack.packages.\${system}.rea-jadx-mcp-jar";
            description = "Package providing the jadx-headless-mcp fat jar.";
          };
        };
      };

      config = mkMerge [
        {
          programs.rea.mcpConfigData = mcpData;
          programs.rea.mcpConfigFile = pkgs.writeText "rea-mcp.json" (builtins.toJSON mcpData);
        }
        (mkIf cfg.enable {
          assertions = [
            {
              assertion = cfg.ghidra.enable -> !(versionOlder cfg.ghidra.package.version ghidraFloor);
              message = "programs.rea.ghidra: Ghidra ${cfg.ghidra.package.version} is below the required ${ghidraFloor}; use a newer programs.rea.ghidra.package.";
            }
            {
              assertion = cfg.ghidra.enable -> versionAtLeast javaPkg.version javaFloor;
              message = "programs.rea.ghidra: Ghidra needs JDK ${javaFloor} or newer (application.java.min), found ${javaPkg.version}; set programs.rea.ghidra.javaPackage / android.package accordingly.";
            }
          ];
          warnings = optional (cfg.ghidra.enable && versionOlder cfg.ghidra.package.version ghidraReaFloor)
            "programs.rea.ghidra: REA 7.1.0 admits only Ghidra >= ${ghidraReaFloor} (found ${cfg.ghidra.package.version}); the Ghidra provider will be rejected.";

          home.packages = [ cfg.package ]
            ++ optional cfg.ghidra.enable cfg.ghidra.package
            ++ optional anyEngine javaPkg;

          home.file."${cfg.configDir}/skills/reverse-engineer-anything".source =
            "${cfg.package}/${cfg.package.passthru.skillPath}";

          home.sessionVariables = engineEnv;
        })
      ];
    };
}
