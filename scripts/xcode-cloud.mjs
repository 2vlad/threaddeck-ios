#!/usr/bin/env node
/**
 * Trigger and inspect Apple Xcode Cloud builds for ThreadDeck via App Store Connect REST API.
 * Uses ~/.config/bb-asc.env (ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8_PEM).
 *
 * Commands:
 *   status                  Show linked SCM repos, Xcode Cloud products, workflows, and latest builds
 *   trigger [workflowId]    Start a new Xcode Cloud build (defaults to the first enabled workflow)
 *   watch <buildRunId>      Poll a build run until completion
 */
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

const APP_ID = process.env.THREADDECK_APP_ID || "6849858433";

function loadAscEnv() {
  const filePath = process.env.ASC_ENV_FILE || path.join(os.homedir(), ".config", "bb-asc.env");
  const env = {};
  if (!fs.existsSync(filePath)) {
    throw new Error(`Missing ASC credentials file: ${filePath}`);
  }
  for (const line of fs.readFileSync(filePath, "utf8").split("\n")) {
    const m = line.match(/^([A-Z0-9_]+)=(.+)$/);
    if (m) env[m[1]] = m[2].trim().replace(/^["']|["']$/g, "");
  }
  return env;
}

function makeJwt() {
  const env = loadAscEnv();
  const { ASC_KEY_ID: keyId, ASC_ISSUER_ID: issuerId } = env;
  let pem = (env.ASC_KEY_P8_PEM || "").replace(/\\n/g, "\n");
  if (pem && !pem.includes("\n")) {
    const body = pem
      .replace(/-----BEGIN PRIVATE KEY-----/, "")
      .replace(/-----END PRIVATE KEY-----/, "")
      .replace(/\s+/g, "");
    pem = `-----BEGIN PRIVATE KEY-----\n${body.match(/.{1,64}/g).join("\n")}\n-----END PRIVATE KEY-----\n`;
  }
  if (!keyId || !issuerId || !pem) {
    throw new Error("Incomplete ASC credentials in ~/.config/bb-asc.env");
  }
  const now = Math.floor(Date.now() / 1000);
  const b64u = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const h = b64u({ alg: "ES256", kid: keyId, typ: "JWT" });
  const p = b64u({ iss: issuerId, iat: now - 30, exp: now + 900, aud: "appstoreconnect-v1" });
  const sig = crypto
    .sign("sha256", Buffer.from(`${h}.${p}`), { key: pem, dsaEncoding: "ieee-p1363" })
    .toString("base64url");
  return `${h}.${p}.${sig}`;
}

async function asc(method, urlPath, body) {
  const jwt = makeJwt();
  const res = await fetch(`https://api.appstoreconnect.apple.com${urlPath}`, {
    method,
    headers: {
      Authorization: `Bearer ${jwt}`,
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
    throw new Error(`ASC ${method} ${urlPath} -> HTTP ${res.status}: ${text.slice(0, 300)}`);
  }
  return json;
}

async function getProductAndWorkflows() {
  const products = await asc("GET", `/v1/ciProducts?filter[app]=${APP_ID}`);
  const product = products.data?.[0] ?? null;
  if (!product) return { product: null, workflows: [] };
  const wf = await asc("GET", `/v1/ciProducts/${product.id}/workflows?limit=20`);
  return { product, workflows: wf.data ?? [] };
}

async function cmdStatus() {
  const [scm, { product, workflows }] = await Promise.all([
    asc("GET", "/v1/scmProviders"),
    getProductAndWorkflows(),
  ]);

  console.log(`SCM providers connected: ${(scm.data ?? []).length}`);
  if (!product) {
    console.log(`Xcode Cloud product for app ${APP_ID}: not initialized yet.`);
    console.log("Complete the 1-time Xcode bootstrap: open ThreadDeck.xcodeproj -> Integrate -> Create Workflow.");
    return;
  }

  console.log(`Product: ${product.attributes.name} (${product.id})`);
  for (const w of workflows) {
    const runs = await asc("GET", `/v1/ciWorkflows/${w.id}/buildRuns?limit=3`);
    const latest = runs.data?.[0];
    const latestStr = latest
      ? `#${latest.attributes.number} ${latest.attributes.executionProgress}/${latest.attributes.completionStatus ?? "-"}`
      : "no runs";
    console.log(
      `  - Workflow ${w.id}: "${w.attributes.name}" enabled=${w.attributes.isEnabled} latest=${latestStr}`,
    );
  }
}

async function cmdTrigger(explicitWorkflowId) {
  let workflowId = explicitWorkflowId;
  if (!workflowId) {
    const { workflows } = await getProductAndWorkflows();
    const target = workflows.find((w) => w.attributes.isEnabled) ?? workflows[0];
    if (!target) {
      throw new Error("No Xcode Cloud workflows found yet. Run the 1-time Xcode bootstrap first.");
    }
    workflowId = target.id;
  }
  const res = await asc("POST", "/v1/ciBuildRuns", {
    data: {
      type: "ciBuildRuns",
      relationships: {
        workflow: { data: { type: "ciWorkflows", id: workflowId } },
      },
    },
  });
  const run = res.data;
  console.log(
    JSON.stringify(
      {
        ok: true,
        buildRunId: run.id,
        number: run.attributes.number,
        executionProgress: run.attributes.executionProgress,
        workflowId,
      },
      null,
      2,
    ),
  );
}

async function cmdWatch(buildRunId) {
  if (!buildRunId) throw new Error("Usage: xcode-cloud.mjs watch <buildRunId>");
  for (;;) {
    const res = await asc("GET", `/v1/ciBuildRuns/${buildRunId}`);
    const a = res.data.attributes;
    console.log(
      `[${new Date().toISOString()}] #${a.number} progress=${a.executionProgress} status=${a.completionStatus ?? "-"}`,
    );
    if (a.executionProgress === "COMPLETE") {
      process.exit(a.completionStatus === "SUCCEEDED" ? 0 : 1);
    }
    await new Promise((r) => setTimeout(r, 15_000));
  }
}

const [cmd = "status", arg] = process.argv.slice(2);
try {
  if (cmd === "status") await cmdStatus();
  else if (cmd === "trigger") await cmdTrigger(arg);
  else if (cmd === "watch") await cmdWatch(arg);
  else {
    console.error("Unknown command. Use: status | trigger [workflowId] | watch <buildRunId>");
    process.exit(2);
  }
} catch (err) {
  console.error(err instanceof Error ? err.message : String(err));
  process.exit(1);
}
