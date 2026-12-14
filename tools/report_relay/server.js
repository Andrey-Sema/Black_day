// Runs the report relay (worker.js) as a plain Node web service, for hosts without Cloudflare
// Workers (Render, a VPS, Docker). Same checks and the same GitHub commit as the Worker; the rate
// limits live in memory, which is enough for one instance. Start: node server.js
//
// Environment: GITHUB_TOKEN, REPORT_REPO, APP_KEY (as in worker.js); PORT (default 8787);
// RATE_LIMIT_PER_MINUTE (per address, default 5); GLOBAL_RATE_LIMIT_PER_MINUTE (everybody,
// default 30); CLIENT_IP_HEADER (header with the player's address behind a proxy, for example
// x-forwarded-for; its first entry is taken). A client can forge that header, so the per-address
// limit only slows honest bursts down: the global limit is what protects the repository.

import { createServer } from "node:http";
import { pathToFileURL } from "node:url";
import { handle, MAX_BODY_BYTES } from "./worker.js";

const MINUTE_MS = 60_000;
const MAX_TRACKED = 10_000;

// A fixed-window limiter with the Cloudflare binding's shape: limit({ key }) -> { success }.
export function memoryLimiter(limit, periodMs = MINUTE_MS, now = Date.now) {
  const windows = new Map();
  return {
    async limit({ key }) {
      const at = now();
      if (windows.size > MAX_TRACKED) {
        for (const [known, entry] of windows) {
          if (at - entry.start >= periodMs) windows.delete(known);
        }
      }
      let entry = windows.get(key);
      if (!entry || at - entry.start >= periodMs) {
        entry = { start: at, count: 0 };
        windows.set(key, entry);
      }
      entry.count += 1;
      return { success: entry.count <= limit };
    },
  };
}

export function clientAddress(request, header) {
  if (header) {
    const value = request.headers[header.toLowerCase()];
    const first = String(Array.isArray(value) ? value[0] : value ?? "").split(",")[0].trim();
    if (first) return first.slice(0, 64);
  }
  return request.socket.remoteAddress || "unknown";
}

function positive(value, fallback) {
  const number = Number(value);
  return Number.isInteger(number) && number > 0 ? number : fallback;
}

// The relay's settings from process.env (or any object with the same names).
export function relayEnv(source) {
  return {
    GITHUB_TOKEN: source.GITHUB_TOKEN || "",
    REPORT_REPO: source.REPORT_REPO || "",
    APP_KEY: source.APP_KEY || "",
    CLIENT_IP_HEADER: source.CLIENT_IP_HEADER || "",
    RATE_LIMITER: memoryLimiter(positive(source.RATE_LIMIT_PER_MINUTE, 5)),
    RATE_LIMITER_ALL: memoryLimiter(positive(source.GLOBAL_RATE_LIMIT_PER_MINUTE, 30)),
  };
}

// Reads the body, at most limit bytes; null when it is bigger.
function readBody(request, limit) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    let done = false;
    request.on("data", (chunk) => {
      if (done) return;
      size += chunk.length;
      if (size > limit) {
        done = true;
        resolve(null);
        return;
      }
      chunks.push(chunk);
    });
    request.on("end", () => {
      if (!done) resolve(Buffer.concat(chunks));
    });
    request.on("error", reject);
  });
}

function send(response, status, data, extra = {}) {
  response.writeHead(status, { "Content-Type": "application/json", ...extra });
  response.end(JSON.stringify(data));
}

export function createRelayServer(env, fetchImpl = fetch) {
  const server = createServer(async (request, response) => {
    try {
      if (Number(request.headers["content-length"] || 0) > MAX_BODY_BYTES) {
        send(response, 413, { error: "report too big" }, { Connection: "close" });
        response.on("finish", () => request.destroy());
        return;
      }
      const hasBody = request.method !== "GET" && request.method !== "HEAD";
      const body = hasBody ? await readBody(request, MAX_BODY_BYTES) : undefined;
      if (body === null) {
        send(response, 413, { error: "report too big" }, { Connection: "close" });
        response.on("finish", () => request.destroy());
        return;
      }
      const headers = new Headers();
      for (let i = 0; i < request.rawHeaders.length; i += 2) {
        headers.append(request.rawHeaders[i], request.rawHeaders[i + 1]);
      }
      const path = (request.url || "/").startsWith("/") ? request.url : "/";
      const relayRequest = new Request(`http://relay${path}`, {
        method: request.method,
        headers,
        body,
      });
      const address = clientAddress(request, env.CLIENT_IP_HEADER);
      const answer = await handle(relayRequest, env, fetchImpl, address);
      response.writeHead(answer.status, Object.fromEntries(answer.headers));
      response.end(Buffer.from(await answer.arrayBuffer()));
    } catch (error) {
      console.warn(JSON.stringify({ event: "report", outcome: "crashed", error: error.message }));
      if (!response.headersSent) send(response, 500, { error: "internal error" });
      else response.end();
    }
  });
  server.requestTimeout = 60_000;
  return server;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const env = relayEnv(process.env);
  const port = positive(process.env.PORT, 8787);
  const server = createRelayServer(env);
  server.listen(port, "0.0.0.0", () => {
    console.log(
      JSON.stringify({
        event: "start",
        port,
        repo: env.REPORT_REPO,
        token: Boolean(env.GITHUB_TOKEN),
        app_key: Boolean(env.APP_KEY),
        ip_header: env.CLIENT_IP_HEADER || "socket",
      }),
    );
  });
  const stop = () => server.close(() => process.exit(0));
  process.on("SIGTERM", stop);
  process.on("SIGINT", stop);
}
