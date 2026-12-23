#!/usr/bin/env node
/**
 * Trigger and monitor Codemagic CI builds for ThreadDeck from Almaty.
 * Reads CODEMAGIC_API_TOKEN (and optional CODEMAGIC_APP_ID) from env or ~/.config/agent-keys.env.
 *
 * Commands:
 *   apps                                   List Codemagic apps and IDs
 *   trigger [workflowId] [branchOrTag]     Start a build (default: ios-testflight on main)
 *   watch <buildId>                        Poll build status until finished / failed
 */
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

function loadKeys() {
  const out = { ...process.env };
  const filePath = path.join(os.homedir(), ".config", "agent-keys.env");
  if (fs.existsSync(filePath)) {
    for (const line of fs.readFileSync(filePath, "utf8").split("\n")) {
      const m = line.match(/^([A-Z0-9_]+)=(.+)$/);
      if (m && !out[m[1]]) out[m[1]] = m[2].trim().replace(/^["']|["']$/g, "");
    }
  }
  return out;
}

const KEYS = loadKeys();
const TOKEN = KEYS.CODEMAGIC_API_TOKEN || "";

async function cm(method, urlPath, body) {
  if (!TOKEN) {
    throw new Error("Missing CODEMAGIC_API_TOKEN (add it via ~/setup/add-key.sh CODEMAGIC_API_TOKEN)");
  }
  const res = await fetch(`https://api.codemagic.io${urlPath}`, {
    method,
    headers: {
      "x-auth-token": TOKEN,
      Accept: "application/json",
      ...(body ? { "Content-Type": "application/json" } : {}),
    },
    ...(body ? { body: JSON.stringify(body) } : {}),
    signal: AbortSignal.timeout(20_000),
  });
  const text = await res.text();
  let json = null;
  try {
    json = JSON.parse(text);
  } catch {
    json = null;
  }
  if (!res.ok) {
    throw new Error(`Codemagic ${method} ${urlPath} -> HTTP ${res.status}: ${text.slice(0, 300)}`);
  }
  return json;
}

async function resolveAppId() {
  if (KEYS.CODEMAGIC_APP_ID) return KEYS.CODEMAGIC_APP_ID;
  const data = await cm("GET", "/apps");
  const apps = data.applications ?? data.apps ?? [];
  const match = apps.find((a) =>
    String(a.appName ?? a.repository?.url ?? "").toLowerCase().includes("threaddeck-ios"),
  );
  if (!match) {
    throw new Error(
      "Could not find threaddeck-ios in Codemagic apps. Connect 2vlad/threaddeck-ios in Codemagic UI or set CODEMAGIC_APP_ID.",
    );
  }
  return match._id ?? match.id;
}

async function cmdApps() {
  const data = await cm("GET", "/apps");
  const apps = data.applications ?? data.apps ?? [];
  console.log(
    JSON.stringify(
      apps.map((a) => ({
        id: a._id ?? a.id,
        name: a.appName ?? a.name,
        repo: a.repository?.url ?? null,
      })),
      null,
      2,
    ),
  );
}

async function cmdTrigger(workflowId = "ios-testflight", ref = "main") {
  const appId = await resolveAppId();
  const isTag = ref.startsWith("v") && /^v\d/.test(ref);
  const payload = isTag
    ? { appId, workflowId, tag: ref }
    : { appId, workflowId, branch: ref };
  const res = await cm("POST", "/builds", payload);
  console.log(
    JSON.stringify(
      {
        ok: true,
        appId,
        workflowId,
        ref,
        buildId: res.buildId ?? res.build?._id ?? res.id,
      },
      null,
      2,
    ),
  );
}

async function cmdWatch(buildId) {
  if (!buildId) throw new Error("Usage: codemagic.mjs watch <buildId>");
  for (;;) {
    const res = await cm("GET", `/builds/${buildId}`);
    const b = res.build ?? res;
    const status = b.status ?? "unknown";
    console.log(`[${new Date().toISOString()}] build=${buildId} status=${status}`);
    if (["finished", "failed", "canceled", "timeout"].includes(status)) {
      process.exit(status === "finished" ? 0 : 1);
    }
    await new Promise((r) => setTimeout(r, 15_000));
  }
}

const [cmd = "apps", a1, a2] = process.argv.slice(2);
try {
  if (cmd === "apps") await cmdApps();
  else if (cmd === "trigger") await cmdTrigger(a1, a2);
  else if (cmd === "watch") await cmdWatch(a1);
  else {
    console.error("Usage: codemagic.mjs apps | trigger [workflowId] [branch|tag] | watch <buildId>");
    process.exit(2);
  }
} catch (err) {
  console.error(err instanceof Error ? err.message : String(err));
  process.exit(1);
}
