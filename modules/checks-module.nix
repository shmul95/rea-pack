{ self, ... }: {
  perSystem = { pkgs, self', ... }:
    let
      lib = pkgs.lib;
      nc = builtins.unsafeDiscardStringContext;
      rea = self'.packages.rea;
      jar = self'.packages.rea-jadx-mcp-jar;

      mkHm = extra: self.inputs.home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        modules = [
          self.homeManagerModules.default
          {
            home.username = "rea-check";
            home.homeDirectory = "/home/rea-check";
            home.stateVersion = "25.05";
            home.enableNixpkgsReleaseCheck = false;
          }
          extra
        ];
      };

      # HM throws on failed assertions; to read them, evaluate the module alone
      # (stubs for the HM options it touches, NO composer) with HM's lib.
      extLib = import (self.inputs.home-manager + "/modules/lib/stdlib-extended.nix") lib;
      mkBare = extra: extLib.evalModules {
        specialArgs = { inherit pkgs; };
        modules = [
          {
            options.assertions = lib.mkOption { type = lib.types.listOf lib.types.raw; default = [ ]; };
            options.warnings = lib.mkOption { type = lib.types.listOf lib.types.str; default = [ ]; };
            options.home.file = lib.mkOption { type = lib.types.attrsOf lib.types.raw; default = { }; };
            options.home.packages = lib.mkOption { type = lib.types.listOf lib.types.raw; default = [ ]; };
            options.home.sessionVariables = lib.mkOption { type = lib.types.attrsOf lib.types.raw; default = { }; };
          }
          self.homeManagerModules.default
          extra
        ];
      };

      # Evaluated only, never built.
      fakeGhidra = v: (pkgs.runCommand "ghidra-fake" { } "mkdir $out") // { version = v; };
      fakeJdk = v: (pkgs.runCommand "jdk-fake" { } "mkdir $out") // { version = v; home = "/fake"; };

      failedOf = b: map (a: a.message) (builtins.filter (a: !a.assertion) b.config.assertions);

      ghidraPath = nc (toString pkgs.ghidra);
      jdkHome = nc (toString pkgs.jdk25.home);
      jarPath = nc (toString jar);
      basePkgs = map (p: nc (toString p)) hmOff.config.home.packages;
      names = hm: builtins.filter (p: !(lib.elem p basePkgs)) (map (p: nc (toString p)) hm.config.home.packages);
      sv = hm: lib.mapAttrs (_: v: nc (toString v)) hm.config.home.sessionVariables;
      mcpEnv = hm: hm.config.programs.rea.mcpConfigData.mcpServers.rea.env or { };
      # HM itself adds absolute-keyed files and a few base packages; compare only ours.
      keys = hm: lib.sort (a: b: a < b) (builtins.filter (k: !(lib.hasPrefix "/" k)) (builtins.attrNames hm.config.home.file));
      forced = hm: builtins.deepSeq (keys hm) (builtins.length hm.config.home.packages >= 1);

      hmOn = mkHm { programs.rea.enable = true; };
      hmRoot = mkHm { programs.rea.enable = true; programs.rea.configDir = ".config/claude-x"; };
      hmG = mkHm { programs.rea.enable = true; programs.rea.ghidra.enable = true; };
      hmA = mkHm { programs.rea.enable = true; programs.rea.android.enable = true; };
      hmGA = mkHm { programs.rea.enable = true; programs.rea.ghidra.enable = true; programs.rea.android.enable = true; };
      hmOff = mkHm { };

      skillKey = ".claude/skills/reverse-engineer-anything";
      engineVars = [ "JAVA_HOME" "GHIDRA_INSTALL_DIR" "REA_JADX_MCP_JAR" ];

      bareOn = mkBare { programs.rea.enable = true; };
      bareOld = mkBare { programs.rea.enable = true; programs.rea.ghidra = { enable = true; package = fakeGhidra "12.0"; }; };
      bareMid = mkBare { programs.rea.enable = true; programs.rea.ghidra = { enable = true; package = fakeGhidra "12.1.2"; }; };
      bareNew = mkBare { programs.rea.enable = true; programs.rea.ghidra.enable = true; };
      bareJdk = mkBare { programs.rea.enable = true; programs.rea.ghidra = { enable = true; javaPackage = fakeJdk "21.0.1"; }; };

      hasInfixIn = s: l: l != [ ] && lib.hasInfix s (builtins.head l);

      checks = {
        "enable: only the skill link" = keys hmOn == [ skillKey ];
        "enable: skill source under rea share/rea/skills" =
          lib.hasPrefix (nc (toString rea)) (nc (toString hmOn.config.home.file.${skillKey}.source))
          && lib.hasSuffix "share/rea/skills/reverse-engineer-anything" (nc (toString hmOn.config.home.file.${skillKey}.source));
        "enable: rea in packages, nothing else" = names hmOn == [ (nc (toString rea)) ];
        "enable: no engine env vars" = lib.all (n: !(builtins.hasAttr n (sv hmOn))) engineVars;
        "enable: mcp config has no env" = !(hmOn.config.programs.rea.mcpConfigData.mcpServers.rea ? env);
        "configDir re-roots the link" = keys hmRoot == [ ".config/claude-x/skills/reverse-engineer-anything" ];
        "mcpConfigFile defined when disabled" = lib.hasPrefix "/nix/store/" (nc (toString hmOff.config.programs.rea.mcpConfigFile));
        "disabled: no files, no packages" = keys hmOff == [ ] && names hmOff == [ ];
        "no settings.json key" = !(lib.any (k: lib.hasSuffix "settings.json" k)
          (lib.concatMap keys [ hmOn hmG hmA hmGA ]));
        "module does not reference composer option" = !(hmOn.config ? programs && hmOn.config.programs ? agentConfig);

        "ghidra: packages have ghidra and jdk" = lib.elem ghidraPath (names hmG) && lib.elem (nc (toString pkgs.jdk25)) (names hmG);
        "ghidra: env" = (sv hmG).GHIDRA_INSTALL_DIR == "${ghidraPath}/lib/ghidra" && (sv hmG).JAVA_HOME == jdkHome
          && !(sv hmG ? REA_JADX_MCP_JAR);
        "ghidra: mcp env" = lib.mapAttrs (_: nc) (mcpEnv hmG) == { GHIDRA_INSTALL_DIR = "${ghidraPath}/lib/ghidra"; JAVA_HOME = jdkHome; };
        "ghidra: installDir prefix/suffix" = lib.hasPrefix ghidraPath (sv hmG).GHIDRA_INSTALL_DIR && lib.hasSuffix "/lib/ghidra" (sv hmG).GHIDRA_INSTALL_DIR;

        "android: env" = (sv hmA).JAVA_HOME == jdkHome && lib.hasPrefix jarPath (sv hmA).REA_JADX_MCP_JAR
          && lib.hasSuffix ".jar" (sv hmA).REA_JADX_MCP_JAR && !(sv hmA ? GHIDRA_INSTALL_DIR);
        "android: mcp env" = lib.hasPrefix jarPath (nc (toString (mcpEnv hmA).REA_JADX_MCP_JAR)) && (nc (toString (mcpEnv hmA).JAVA_HOME)) == jdkHome;
        "android: jdk in packages" = lib.elem (nc (toString pkgs.jdk25)) (names hmA);

        "both: single JAVA_HOME and both engine vars" = (sv hmGA).JAVA_HOME == jdkHome
          && lib.hasPrefix jarPath (sv hmGA).REA_JADX_MCP_JAR && lib.hasSuffix "/lib/ghidra" (sv hmGA).GHIDRA_INSTALL_DIR
          && builtins.attrNames (mcpEnv hmGA) == [ "GHIDRA_INSTALL_DIR" "JAVA_HOME" "REA_JADX_MCP_JAR" ];

        "matrix forces under real home-manager" = lib.all forced [ hmOn hmRoot hmG hmA hmGA ];

        "bare default: no failed assertions" = failedOf bareOn == [ ];
        "bare ghidra 12.0: exactly one failure naming 12.1" = builtins.length (failedOf bareOld) == 1 && hasInfixIn "12.1" (failedOf bareOld);
        "bare ghidra 12.1.2: ok with warning naming 12.2" = failedOf bareMid == [ ]
          && builtins.length bareMid.config.warnings == 1 && hasInfixIn "12.2" bareMid.config.warnings;
        "bare ghidra pinned: no failure, no warning" = failedOf bareNew == [ ] && bareNew.config.warnings == [ ];
        "bare jdk 21 with ghidra: exactly one failure naming 25" = builtins.length (failedOf bareJdk) == 1 && hasInfixIn "25" (failedOf bareJdk);
        "bare: no settings.json key" = !(lib.any (k: lib.hasSuffix "settings.json" k) (builtins.attrNames bareNew.config.home.file));
        "bare: no composer option" = !(bareNew.config ? programs && bareNew.config.programs ? agentConfig);
      };
      failures = lib.attrNames (lib.filterAttrs (_: v: !v) checks);
    in {
      checks.rea-module = pkgs.runCommand "rea-module"
        {
          # Plain strings, readable by `nix eval --raw` without building.
          ghidraVersion = pkgs.ghidra.version;
          jdkVersion = pkgs.jdk25.version;
        } ''
        ${lib.optionalString (failures != [ ]) ''
          printf 'FAILED: %s\n' ${lib.escapeShellArgs failures} >&2
          printf 'assertion messages: %s\n' ${lib.escapeShellArg (builtins.toJSON (failedOf bareOld ++ failedOf bareJdk))} >&2
          exit 1
        ''}
        export HOME=$TMPDIR/home
        mkdir -p "$HOME/.claude/skills/user-skill"
        ln -s ${rea}/share/rea/skills/reverse-engineer-anything "$HOME/.claude/skills/reverse-engineer-anything"
        test -f "$HOME/.claude/skills/reverse-engineer-anything/SKILL.md"
        echo user > "$HOME/.claude/skills/user-skill/SKILL.md"
        test -w "$HOME/.claude/skills/user-skill/SKILL.md"
        test ! -L "$HOME/.claude/skills/user-skill"
        echo "ok: ghidra $ghidraVersion, jdk $jdkVersion (evaluated only)" | tee $out
      '';
    };
}
