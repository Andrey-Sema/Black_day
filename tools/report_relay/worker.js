// Black Day report relay (Cloudflare Worker). The game sends a gzip'd JSON bundle
// (src/core/report_bundle.gd) here; the relay checks it, commits the report and the logs to a
// private GitHub repository and opens an issue there. The GitHub token lives only in this
// Worker's secrets, never in the game. Setup: docs/release/REPORTS.md.
//
// Bindings: GITHUB_TOKEN (secret, fine-grained: Contents and Issues read/write on REPORT_REPO
// only), REPORT_REPO ("owner/name"), APP_KEY (optional, must match the game's
// black_day/reports/app_key), RATE_LIMITER (optional rate limit binding, per address).

export const MAX_BODY_BYTES = 1600 * 1024;
export const MAX_JSON_BYTES = 8 * 1024 * 1024;
export const MAX_LOGS = 8;
const BRANCH = "main";
const API = "https://api.github.com";

export default {
  async fetch(request, env) {
    return handle(request, env, fetch);
  },
};

export async function handle(request, env, fetchImpl) {
  const url = new URL(request.url);
  if (request.method !== "POST" || url.pathname !== "/report") {
    return reply(404, { error: "not found" });
  }
  if (env.APP_KEY && request.headers.get("X-Black-Day-Key") !== env.APP_KEY) {
    return reply(403, { error: "unknown client" });
  }
  if (!env.GITHUB_TOKEN || !/^[\w.-]+\/[\w.-]+$/.test(env.REPORT_REPO || "")) {
    return reply(500, { error: "relay is not configured" });
  }
  const declared = Number(request.headers.get("Content-Length") || "0");
  if (declared > MAX_BODY_BYTES) {
    return reply(413, { error: "report too big" });
  }
  if (env.RATE_LIMITER) {
    const address = request.headers.get("CF-Connecting-IP") || "unknown";
    const { success } = await env.RATE_LIMITER.limit({ key: address });
    if (!success) {
      return reply(429, { error: "too many reports, try later" });
    }
  }
  const body = new Uint8Array(await request.arrayBuffer());
  if (body.length === 0 || body.length > MAX_BODY_BYTES) {
    return reply(413, { error: "report too big or empty" });
  }
  let bundle;
  try {
    bundle = JSON.parse(await gunzip(body, MAX_JSON_BYTES));
  } catch (error) {
    return reply(400, { error: "not a gzip'd JSON report" });
  }
  const problem = validate(bundle);
  if (problem) {
    return reply(400, { error: problem });
  }
  const github = new GitHub(env.GITHUB_TOKEN, env.REPORT_REPO, fetchImpl);
  const folder = folderFor(bundle, new Date());
  try {
    await github.commit(filesFor(bundle, folder), `Report ${folder}`);
    const issue = await github.issue(issueTitle(bundle), issueBody(bundle, folder, env.REPORT_REPO));
    return reply(201, { id: folder, issue });
  } catch (error) {
    console.log(`report ${folder} failed: ${error.message}`);
    return reply(502, { error: "could not store the report" });
  }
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

export function validate(bundle) {
  if (!bundle || typeof bundle !== "object" || Array.isArray(bundle)) return "not an object";
  if (bundle.schema !== 1) return "unknown schema";
  if (typeof bundle.build !== "string" || bundle.build.length > 32) return "bad build";
  if (!bundle.report || typeof bundle.report !== "object") return "no report";
  const logs = bundle.logs ?? {};
  if (typeof logs !== "object" || Array.isArray(logs)) return "bad logs";
  const names = Object.keys(logs);
  if (names.length > MAX_LOGS) return "too many logs";
  for (const name of names) {
    if (typeof logs[name] !== "string") return "bad log";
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
  constructor(token, repo, fetchImpl) {
    this.token = token;
    this.repo = repo;
    this.fetch = fetchImpl;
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
    headers: { "Content-Type": "application/json" },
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
