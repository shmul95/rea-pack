# rea-pack

Nix packaging for [REA](https://rea.tools) (`rea-agents`, upstream `morluto/rea`): the reverse-engineering CLI, MCP server and agent skill. This pack is unofficial and not affiliated with the upstream project.

## What it provides

| Output | Description |
|---|---|
| `packages.<system>.rea` | `rea-agents` 7.1.0 (`bin/rea`, `bin/rea-agents`, the `reverse-engineer-anything` skill, license notices). Closure about 363 MiB. |
| `packages.<system>.rea-jadx-mcp-jar` | The pinned `jadx-headless-mcp` 0.8.0 jar needed by the Android provider. |
| `packages.<system>.rea-mcp-config` | A JSON MCP config whose `rea` server runs the Nix-built `rea mcp` by store path (not npx). |
| `homeManagerModules.default` | The `programs.rea` Home Manager module. |
| `overlays.default` | Adds `rea`, `rea-jadx-mcp-jar`, `rea-mcp-config` to nixpkgs. |
| `lib.mkReaMcpConfig` | `{ pkgs, rea, env }` -> MCP config file, for building your own registration. |

## Why `rea setup` is never run

REA's own `npx rea-agents setup` / `rea setup` writes agent configuration and can download engines. This pack never runs it. The npm tarball is pinned by sha512 and unpacked into the store. Upstream's `mcp.json` uses `npx -y rea-agents@<version> mcp`; this pack's config uses the store path instead. Nothing here edits `~/.claude.json`.

## Adoption

```nix
{
  inputs.rea.url = "github:shmul95/rea-pack";  # exists only once the owner approves publishing
  inputs.rea.inputs.nixpkgs.follows = "nixpkgs";
  inputs.rea.inputs.home-manager.follows = "home-manager";
}
```

```nix
{ inputs, ... }: {
  imports = [ inputs.rea.homeManagerModules.default ];
  programs.rea = {
    enable = true;
    ghidra.enable = true;   # optional
    android.enable = true;  # optional
  };
}
```

Options:

| Option | Meaning |
|---|---|
| `enable` | Put `rea` on PATH and link the skill into `<configDir>/skills/reverse-engineer-anything` (a per-entry link; other skills stay writable). |
| `package` | The `rea-agents` package. |
| `configDir` | Agent config dir relative to `$HOME` (default `.claude`). |
| `mcpConfigFile` | Read-only store path of the MCP config JSON (defined even when disabled). |
| `ghidra.{enable,package,javaPackage}` | Adds Ghidra and a JDK; sets `GHIDRA_INSTALL_DIR` (`${ghidra}/lib/ghidra`) and `JAVA_HOME`. |
| `android.{enable,package,jadxJar}` | Adds a JDK; sets `JAVA_HOME` and `REA_JADX_MCP_JAR`. |

## MCP registration and coexistence

The pack only produces the config file. Passing it is the launcher's job (Phase 10 of the owner's workflow). The launcher adds it next to any other `--mcp-config` files and must not use `--strict-mcp-config`:

```sh
claude --mcp-config ${config.programs.rea.mcpConfigFile} --mcp-config <other-config>
```

The server is named `rea`, which avoids collisions with other registrations. Coexistence is verified by the `rea-mcp-coexist` check (merge test plus a no-network handshake) and by `tests/claude-probe.sh`, which runs a real `claude` in a temporary HOME with two config files and expects both servers connected.

## Engines

- **Ghidra.** REA 7.1.0 is verified on Ghidra 12.2 and admits only Ghidra 12.x with minor >= 2. The module's hard assertion floor is 12.1 (the roadmap text); between 12.1 and 12.2 it only warns, and REA itself will reject the provider. The pinned nixpkgs ships 12.2.
- **JDK 25 by default.** Ghidra 12.2 declares `application.java.min=25`, and REA prefers an explicit `JAVA_HOME` over PATH (it ignores nixpkgs' `launch.sh` wrapper), so a JDK 21 `JAVA_HOME` would break the Ghidra provider. With Ghidra enabled the module asserts JDK >= 25. JDK 25 also satisfies JADX.
- **JADX.** The Android path needs the separately pinned `jadx-headless-mcp` jar (0.8.0, not inside the npm tarball), exposed through `REA_JADX_MCP_JAR`, plus a full JDK >= 17 with `jdk.compiler`. `JAVA_HOME` alone is not enough. `pkgs.jadx` is not added.
- Not provided: apktool, adb, IDA, Hopper, Kuna.

## Platform

x86_64-linux and aarch64-linux only. Darwin, Windows and musl native addons are removed from the package.

## Updates

A weekly `bump.yml` workflow (also manually dispatchable) runs three jobs: candidate (`scripts/bump.sh` re-derives version, sha512 and the jar pin), verify (both architectures), publish (commit and tag `v<version>` only on green). Consumers pin by lock rev.

## Licensing

This pack is MIT (see `LICENSE`). Upstream `rea-agents` is MIT; its `LICENSE` and `THIRD_PARTY_NOTICES.md` ship in `share/doc/rea-agents` of the package. Ghidra and `jadx-headless-mcp` are Apache-2.0.

## Local verification

```sh
nix flake check --all-systems --no-build
nix build .#checks.x86_64-linux.{rea-package,rea-jadx-pin,rea-mcp-coexist,rea-module} --no-link
nix shell nixpkgs#jq nixpkgs#shellcheck nixpkgs#gnutar -c bash tests/bump-test.sh
bash tests/claude-probe.sh   # prints OK, or SKIP without claude
nix run nixpkgs#actionlint -- .github/workflows/*.yml
```
