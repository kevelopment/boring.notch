// Drop-in Pi extension for boring.notch Agents tab (127.0.0.1:47821).
// Tracks ONLY top-level Pi sessions (subagents ignored) and deduplicates with Herdr via HC_TERMINAL_ID.
import type { ExtensionAPI } from "@mariozechner/pi-coding-agent";
import { basename } from "node:path";

const PORT = process.env.BORING_NOTCH_AGENTS_PORT || "47821";
const FOCUS_PORT = process.env.BORING_NOTCH_HERDR_FOCUS_PORT || "47822";
const BASE = `http://127.0.0.1:${PORT}/agents`;

function detectHost(): { source: string; focus_url?: string } {
  if (process.env.ITERM_SESSION_ID) {
    return {
      source: "iterm:pi",
      focus_url: `http://127.0.0.1:${FOCUS_PORT}/focus-iterm/${encodeURIComponent(process.env.ITERM_SESSION_ID)}`,
    };
  }
  const tp = process.env.TERM_PROGRAM;
  if (tp === "iTerm.app") return { source: "iterm:pi", focus_url: `http://127.0.0.1:${FOCUS_PORT}/focus-app/iTerm` };
  if (tp === "ghostty") return { source: "ghostty:pi", focus_url: `http://127.0.0.1:${FOCUS_PORT}/focus-app/Ghostty` };
  if (tp === "Apple_Terminal") return { source: "terminal:pi", focus_url: `http://127.0.0.1:${FOCUS_PORT}/focus-app/Terminal` };
  if (tp === "WarpTerminal") return { source: "warp:pi", focus_url: `http://127.0.0.1:${FOCUS_PORT}/focus-app/Warp` };
  if (tp === "vscode") return { source: "vscode:pi" };
  return { source: "pi" };
}

export default function (pi: ExtensionAPI) {
  if (process.env.PI_SUBAGENT || process.env.HC_PARENT) return;

  const hcId = process.env.HC_TERMINAL_ID;
  const id = hcId ? `hc-${hcId}` : `pi-${process.pid}`;
  const cwd = process.cwd();
  const name = basename(cwd);
  const host = hcId ? { source: "herdr:pi" } : detectHost();

  const post = (status: string, summary?: string) => {
    const body = hcId
      ? { status, summary }
      : { name, status, summary, cwd, source: host.source, ...(host.focus_url ? { focus_url: host.focus_url } : {}) };
    fetch(`${BASE}/${encodeURIComponent(id)}`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body),
    }).catch(() => {});
  };

  pi.on("session_start", async () => post("sleeping", "Ready"));
  pi.on("agent_start", async () => post("working", "Thinking…"));
  pi.on("tool_call", async (event) => post("working", `Running ${event.toolName}`));
  pi.on("agent_end", async () => post("unread", "Turn finished"));
  pi.on("session_shutdown", async () => {
    await fetch(`${BASE}/${encodeURIComponent(id)}`, { method: "DELETE" }).catch(() => {});
  });
}
