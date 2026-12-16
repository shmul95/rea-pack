{ ... }: {
  perSystem = { pkgs, self', ... }: {
    checks.rea-mcp-coexist = pkgs.runCommand "rea-mcp-coexist-check" {
      nativeBuildInputs = [ pkgs.jq pkgs.nodejs_22 pkgs.gnugrep ];
    } ''
      fail() { echo "FAIL: $*" >&2; exit 1; }
      cfg=${self'.packages.rea-mcp-config}

      # shmulsidian-shaped stub: no personal paths
      cat > other.json <<'JSON'
      {"mcpServers":{"shmulsidian":{"command":"/vault-example/bin/shmulsidian-mcp","args":["--vault","/vault-example"]}}}
      JSON

      # (1) shape of the rea config
      jq -e '.mcpServers | keys == ["rea"]' $cfg >/dev/null || fail "rea config keys"
      jq -e '.mcpServers.rea.command | test("^/nix/store/.+/bin/rea$")' $cfg >/dev/null || fail "command not a store path to bin/rea"
      jq -e '.mcpServers.rea.args == ["mcp"]' $cfg >/dev/null || fail "args"
      jq -e '.mcpServers.rea | has("env") | not' $cfg >/dev/null || fail "unexpected env"
      if grep -E 'npx|rea-agents@' $cfg; then fail "npx / rea-agents@ in config"; fi

      # (2) merge with the semantics claude applies to several --mcp-config files:
      # union of mcpServers, later file wins on identical names.
      jq -s 'reduce .[] as $f ({mcpServers:{}}; .mcpServers += $f.mcpServers)' $cfg other.json > merged.json
      jq -e '.mcpServers | keys == ["rea","shmulsidian"]' merged.json >/dev/null || fail "merged keys"
      jq -e --slurpfile a $cfg --slurpfile b other.json \
        '.mcpServers.rea == $a[0].mcpServers.rea and .mcpServers.shmulsidian == $b[0].mcpServers.shmulsidian' \
        merged.json >/dev/null || fail "entries not byte-identical to sources"

      # (3) collision control: if shmulsidian's config also defined "rea", the two would collapse
      # into one key and one side would override the other. This is the executable justification
      # for the pack using the distinct server name "rea" (tool names mcp__rea__*) while
      # shmulsidian keeps its own name.
      cat > collide.json <<'JSON'
      {"mcpServers":{"rea":{"command":"/vault-example/bin/other","args":[]}}}
      JSON
      jq -s 'reduce .[] as $f ({mcpServers:{}}; .mcpServers += $f.mcpServers)' $cfg collide.json > collided.json
      jq -e '.mcpServers | keys == ["rea"]' collided.json >/dev/null || fail "collision not demonstrated"
      jq -e '.mcpServers.rea.command == "/vault-example/bin/other"' collided.json >/dev/null || fail "collision winner"

      # (4) the command taken from the config file completes the handshake
      cmd=$(jq -r .mcpServers.rea.command $cfg)
      export HOME=$TMPDIR/home; mkdir -p $HOME
      node ${../tests/mcp-probe.mjs} "$cmd" $HOME ${self'.packages.rea.version}

      echo ok > $out
    '';
  };
}
