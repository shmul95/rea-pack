// Usage: node mcp-probe.mjs <exe> <home> <expectedVersion> [--env-json '{...}']
// Spawns `<exe> mcp`, performs an MCP initialize + tools/list handshake over stdio.
import { spawn } from "node:child_process";

const [exe, home, expected, ...rest] = process.argv.slice(2);
if (!exe || !home || !expected) {
  console.error("usage: mcp-probe.mjs <exe> <home> <expectedVersion> [--env-json '{...}']");
  process.exit(64);
}
let extra = {};
const i = rest.indexOf("--env-json");
if (i >= 0) extra = JSON.parse(rest[i + 1]);

// PATH is deliberately bogus: the wrapper must not need it.
const child = spawn(exe, ["mcp"], {
  env: { HOME: home, PATH: "/nonexistent", ...extra },
  stdio: ["pipe", "pipe", "pipe"],
});
let stderr = "";
child.stderr.on("data", (d) => (stderr += d));

const watchdog = setTimeout(() => {
  console.error("probe timeout; stderr:\n" + stderr);
  child.kill("SIGKILL");
  process.exit(2);
}, 60000);

const waiters = new Map();
let buf = "";
child.stdout.on("data", (d) => {
  buf += d;
  let nl;
  while ((nl = buf.indexOf("\n")) >= 0) {
    const line = buf.slice(0, nl).trim();
    buf = buf.slice(nl + 1);
    if (!line) continue;
    let msg;
    try { msg = JSON.parse(line); } catch { continue; }
    const w = waiters.get(msg.id);
    if (w) { waiters.delete(msg.id); w(msg); }
  }
});
child.on("exit", (code) => {
  if (waiters.size) {
    console.error(`child exited early (${code}); stderr:\n` + stderr);
    process.exit(3);
  }
});

const send = (m) => child.stdin.write(JSON.stringify(m) + "\n");
const request = (id, method, params) =>
  new Promise((res) => { waiters.set(id, res); send({ jsonrpc: "2.0", id, method, params }); });
const fail = (msg) => { console.error("FAIL: " + msg + "\n" + stderr); child.kill("SIGKILL"); process.exit(1); };

const init = await request(1, "initialize", {
  protocolVersion: "2025-06-18",
  capabilities: {},
  clientInfo: { name: "probe", version: "0" },
});
const si = init.result?.serverInfo;
if (!si || si.name !== "rea") fail("serverInfo.name != rea: " + JSON.stringify(si));
if (si.version !== expected) fail(`serverInfo.version ${si.version} != ${expected}`);
console.log("serverInfo " + JSON.stringify(si));
send({ jsonrpc: "2.0", method: "notifications/initialized" });
const tl = await request(2, "tools/list", {});
const n = tl.result?.tools?.length ?? 0;
if (n < 200) fail("tools/list returned only " + n);
console.log("tools " + n);
clearTimeout(watchdog);
child.kill();
process.exit(0);
