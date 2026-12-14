// Black Day report relay (Cloudflare Worker, or Node through server.js). The game sends a gzip'd
// JSON bundle (src/core/report_bundle.gd) here; the relay checks it, commits the report and the
// logs to a private GitHub repository and opens an issue there. The GitHub token lives only in
// the relay's secrets, never in the game. Setup: docs/release/REPORTS.md.
//
// Bindings: GITHUB_TOKEN (secret, fine-grained: Contents and Issues read/write on REPORT_REPO
// only), REPORT_REPO ("owner/name"), APP_KEY (optional, must match the game's
// black_day/reports/app_key), RATE_LIMITER (optional, per address), RATE_LIMITER_ALL (optional,
// one budget for everybody: a forged address cannot get past it).
//
// Every request leaves one JSON log line (event "report"): the outcome, the HTTP status, the
// size, the build and the platform. No address, no token and no report text goes to the log.

export const MAX_BODY_BYTES = 1600 * 1024;
export const MAX_JSON_BYTES = 8 * 1024 * 1024;
export const MAX_LOGS = 8;
export const MAX_DEVICE_FIELDS = 16;
export const GITHUB_TIMEOUT_MS = 10_000;
const BRANCH = "main";
const API = "https://api.github.com";
const GZIP_TYPES = ["application/gzip", "application/x-gzip"];

export default {
  async fetch(request, env) {
    return handle(request, env, fetch, request.headers.get("CF-Connecting-IP") || "unknown");
  },
};

export async function handle(request, env, fetchImpl, address = "unknown") {
  const started = Date.now();
  const entry = { event: "report", method: request.method, path: "" };
  const finish = (status, data, outcome, extra = {}) => {
    Object.assign(entry, extra, { status, outcome, ms: Date.now() - started });
    (status >= 500 ? console.warn : console.log)(JSON.stringify(entry));
    return reply(status, data);
  };
  let url;
  try {
    url = new URL(request.url);
  } catch {
    return finish(400, { error: "bad address" }, "bad_url");
  }
  entry.path = url.pathname.slice(0, 40);
  if (request.method === "GET" && url.pathname === "/health") {
    return reply(200, { ok: true, configured: configured(env) });
  }
  if (request.method !== "POST" || url.pathname !== "/report") {
    return finish(404, { error: "not found" }, "not_found");
  }
  if (env.APP_KEY && !sameKey(request.headers.get("X-Black-Day-Key"), env.APP_KEY)) {
    return finish(403, { error: "unknown client" }, "bad_key");
  }
  if (!configured(env)) {
    return finish(500, { error: "relay is not configured" }, "not_configured");
  }
  const type = (request.headers.get("Content-Type") || "").split(";")[0].trim().toLowerCase();
  if (!GZIP_TYPES.includes(type)) {
    return finish(415, { error: "send application/gzip" }, "bad_type");
  }
  const declared = Number(request.headers.get("Content-Length") || "0");
  if (declared > MAX_BODY_BYTES) {
    return finish(413, { error: "report too big" }, "too_big", { bytes: declared });
  }
  if (env.RATE_LIMITER_ALL) {
    const { success } = await env.RATE_LIMITER_ALL.limit({ key: "all" });
    if (!success) return finish(429, { error: "too many reports, try later" }, "limited_all");
  }
  if (env.RATE_LIMITER) {
    const { success } = await env.RATE_LIMITER.limit({ key: address });
    if (!success) return finish(429, { error: "too many reports, try later" }, "limited");
  }
  const body = new Uint8Array(await request.arrayBuffer());
  entry.bytes = body.length;
  if (body.length === 0 || body.length > MAX_BODY_BYTES) {
    return finish(413, { error: "report too big or empty" }, "too_big");
  }
  let bundle;
  try {
    bundle = JSON.parse(await gunzip(body, MAX_JSON_BYTES));
  } catch {
    return finish(400, { error: "not a gzip'd JSON report" }, "bad_gzip");
  }
  const problem = validate(bundle);
  if (problem) {
    return finish(400, { error: problem }, "invalid", { problem });
  }
  entry.build = bundle.build;
  entry.os = plain(bundle.device?.os ?? "", 20);
  entry.install = typeof bundle.install === "string" ? bundle.install.slice(0, 8) : "";
  const github = new GitHub(env.GITHUB_TOKEN, env.REPORT_REPO, fetchImpl);
  const folder = folderFor(bundle, new Date());
  entry.folder = folder;
  try {
    await github.commit(filesFor(bundle, folder), `Report ${folder}`);
  } catch (error) {
    return finish(502, { error: "could not store the report" }, "github_failed", explain(error));
  }
  // The files are stored: a failed issue must not make the game send the same report again.
  let issue = null;
  try {
    issue = await github.issue(issueTitle(bundle), issueBody(bundle, folder, env.REPORT_REPO));
  } catch (error) {
    Object.assign(entry, { issue_failed: true }, explain(error));
  }
  return finish(201, { id: folder, issue }, "stored", { issue });
}

function configured(env) {
  return Boolean(env.GITHUB_TOKEN) && /^[\w.-]+\/[\w.-]+$/.test(env.REPORT_REPO || "");
}

// Equal strings in time that does not depend on where they differ.
export function sameKey(given, expected) {
  const a = new TextEncoder().encode(String(given ?? ""));
  const b = new TextEncoder().encode(String(expected));
  let diff = a.length ^ b.length;
  for (let i = 0; i < b.length; i++) diff |= (a[i] ?? 0) ^ b[i];
  return diff === 0;
}

// What went wrong with GitHub, for the log: the status and a hint, never the token.
function explain(error) {
  const status = error.status ?? 0;
  let hint = "network or GitHub error";
  if (error.name === "TimeoutError" || error.name === "AbortError") hint = "GitHub did not answer";
  else if (status === 401) hint = "GITHUB_TOKEN is wrong or expired";
  else if (status === 403 || status === 404) hint = "GITHUB_TOKEN has no access to REPORT_REPO";
  else if (status === 409) hint = "REPORT_REPO is empty: create it with a README";
  else if (status === 429) hint = "GitHub rate limit";
  return { github_status: status, hint };
}

export async function gunzip(bytes, limit) {
  const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"));
  const reader = stream.getReader();
  const parts = [];
  let size = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.length;
    if (size > limit) {
      await reader.cancel();
      throw new Error("decompressed report too big");
    }
    parts.push(value);
  }
  return new TextDecoder().decode(concat(parts, size));
}

const isObject = (value) => Boolean(value) && typeof value === "object" && !Array.isArray(value);
const optionalText = (value, limit) =>
  value === undefined || (typeof value === "string" && value.length <= limit);

export function validate(bundle) {
  if (!isObject(bundle)) return "not an object";
  if (bundle.schema !== 1) return "unknown schema";
  if (typeof bundle.build !== "string" || !/^[\w.+-]{1,32}$/.test(bundle.build)) return "bad build";
  if (!isObject(bundle.report)) return "no report";
  if (!optionalText(bundle.summary, 4096)) return "bad summary";
  if (!optionalText(bundle.created, 40)) return "bad created";
  if (bundle.install !== undefined && !/^[0-9a-f]{32}$/.test(String(bundle.install))) {
    return "bad install";
  }
  const device = bundle.device ?? {};
  if (!isObject(device)) return "bad device";
  const fields = Object.entries(device);
  if (fields.length > MAX_DEVICE_FIELDS) return "too many device fields";
  for (const [, value] of fields) {
    const kind = typeof value;
    if (kind !== "string" && kind !== "number" && kind !== "boolean") return "bad device field";
    if (kind === "string" && value.length > 256) return "bad device field";
  }
  const logs = bundle.logs ?? {};
  if (!isObject(logs)) return "bad logs";
  const names = Object.keys(logs);
  if (names.length > MAX_LOGS) return "too many logs";
  for (const name of names) {
    if (name.length > 128 || typeof logs[name] !== "string") return "bad log";
  }
  return "";
}

// reports/2026-12-12/0.26.0-android-1a2b3c4d: day, build, platform and a random tail.
export function folderFor(bundle, now) {
  const day = now.toISOString().slice(0, 10);
  const platform = safe(String(bundle.device?.os ?? "unknown")).toLowerCase();
  const tail = crypto.randomUUID().slice(0, 8);
  return `reports/${day}/${safe(bundle.build)}-${platform}-${tail}`;
}

export function filesFor(bundle, folder) {
  const { logs = {}, ...rest } = bundle;
  const files = [{ path: `${folder}/report.json`, content: JSON.stringify(rest, null, 2) }];
  for (const [name, text] of Object.entries(logs)) {
    const file = safe(name).replace(/\.log$/, "") + ".log";
    files.push({ path: `${folder}/logs/${file}`, content: text });
  }
  return files;
}

export function issueTitle(bundle) {
  const device = bundle.device ?? {};
  const parts = [bundle.build, device.os, device.model].map((part) => plain(part ?? "", 40));
  return `[report] ${parts.filter(Boolean).join(" · ")}: ${plain(bundle.summary ?? "", 60)}`;
}

export function issueBody(bundle, folder, repo) {
  const device = bundle.device ?? {};
  const rows = Object.entries(device)
    .map(([key, value]) => `| ${plain(key, 40)} | ${plain(value, 80)} |`)
    .join("\n");
  const problems = Array.isArray(bundle.report?.problems) ? bundle.report.problems : [];
  const fenced = problems.map((line) => String(line).slice(0, 300)).join("\n");
  return [
    `Files: https://github.com/${repo}/tree/${BRANCH}/${folder}`,
    "",
    "| field | value |",
    "|---|---|",
    rows,
    "",
    "Problems reported by the game:",
    "```text",
    fenced.replaceAll("```", "'''") || "(none)",
    "```",
    "",
    `Install: \`${plain(bundle.install ?? "", 40)}\` · created ${plain(bundle.created ?? "", 30)}`,
  ].join("\n");
}

export class GitHub {
  constructor(token, repo, fetchImpl, timeoutMs = GITHUB_TIMEOUT_MS) {
    this.token = token;
    this.repo = repo;
    this.fetch = fetchImpl;
    this.timeoutMs = timeoutMs;
  }

  async call(method, path, body) {
    const response = await this.fetch(`${API}/repos/${this.repo}${path}`, {
      method,
      headers: {
        Authorization: `Bearer ${this.token}`,
        Accept: "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "black-day-report-relay",
        "Content-Type": "application/json",
      },
      body: body === undefined ? undefined : JSON.stringify(body),
      signal: AbortSignal.timeout(this.timeoutMs),
    });
    const text = await response.text();
    if (!response.ok) {
      const error = new Error(`${method} ${path}: HTTP ${response.status} ${text.slice(0, 200)}`);
      error.status = response.status;
      throw error;
    }
    return text ? JSON.parse(text) : {};
  }

  // One commit with every file; retried when another report moved the branch meanwhile.
  async commit(files, message) {
    const blobs = [];
    for (const file of files) {
      const blob = await this.call("POST", "/git/blobs", { content: file.content, encoding: "utf-8" });
      blobs.push({ path: file.path, mode: "100644", type: "blob", sha: blob.sha });
    }
    for (let attempt = 0; ; attempt++) {
      const ref = await this.call("GET", `/git/ref/heads/${BRANCH}`);
      const head = ref.object.sha;
      const parent = await this.call("GET", `/git/commits/${head}`);
      const tree = await this.call("POST", "/git/trees", { base_tree: parent.tree.sha, tree: blobs });
      const commit = await this.call("POST", "/git/commits", {
        message,
        tree: tree.sha,
        parents: [head],
      });
      try {
        await this.call("PATCH", `/git/refs/heads/${BRANCH}`, { sha: commit.sha });
        return commit.sha;
      } catch (error) {
        if (error.status !== 422 || attempt >= 2) throw error;
      }
    }
  }

  async issue(title, body) {
    const issue = await this.call("POST", "/issues", { title, body });
    return issue.number;
  }
}

function reply(status, data) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}

function safe(text) {
  return String(text).replace(/[^A-Za-z0-9_.-]/g, "_").replace(/^\.+/, "_").slice(0, 64) || "_";
}

// One line of plain text for Markdown: no table pipes, mentions, links or fences.
function plain(value, limit) {
  return String(value)
    .replace(/[\r\n|`<>@\[\]]/g, " ")
    .trim()
    .slice(0, limit);
}

function concat(parts, size) {
  const out = new Uint8Array(size);
  let offset = 0;
  for (const part of parts) {
    out.set(part, offset);
    offset += part.length;
  }
  return out;
}
