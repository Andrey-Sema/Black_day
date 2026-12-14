// Run: node --test tools/report_relay/*.test.js (Node 20+). The Node server around worker.js.
import { test } from "node:test";
import assert from "node:assert/strict";
import { gzipSync } from "node:zlib";
import { request } from "node:http";
import { createRelayServer, memoryLimiter, relayEnv } from "./server.js";
import { MAX_BODY_BYTES } from "./worker.js";

const BUNDLE = {
  schema: 1,
  build: "0.26.0",
  install: "b".repeat(32),
  device: { os: "Windows" },
  report: { problems: ["manual"] },
  logs: {},
};

function fakeGitHub() {
  const calls = [];
  const fetchImpl = async (url, init) => {
    const path = new URL(url).pathname.replace("/repos/owner/reports", "");
    calls.push(path);
    const json = (status, data) => new Response(JSON.stringify(data), { status });
    if (path === "/git/blobs") return json(201, { sha: "blob" });
    if (path === "/git/ref/heads/main") return json(200, { object: { sha: "head" } });
    if (path === "/git/commits/head") return json(200, { tree: { sha: "tree0" } });
    if (path === "/git/trees") return json(201, { sha: "tree1" });
    if (path === "/git/commits") return json(201, { sha: "commit1" });
    if (path === "/git/refs/heads/main") return json(200, {});
    if (path === "/issues") return json(201, { number: 3 });
    return json(404, {});
  };
  return { calls, fetchImpl };
}

async function withServer(env, fn) {
  const github = fakeGitHub();
  const server = createRelayServer(env, github.fetchImpl);
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const saved = [console.log, console.warn];
  console.log = console.warn = () => {};
  try {
    await fn(server.address().port, github);
  } finally {
    [console.log, console.warn] = saved;
    await new Promise((resolve) => server.close(resolve));
  }
}

// A raw HTTP call, so the test controls Content-Length and streaming.
function call(port, { method = "POST", path = "/report", headers = {}, chunks = [] } = {}) {
  return new Promise((resolve, reject) => {
    const req = request({ port, host: "127.0.0.1", method, path, headers }, (res) => {
      const parts = [];
      res.on("data", (part) => parts.push(part));
      res.on("end", () => resolve({ status: res.statusCode, body: Buffer.concat(parts).toString() }));
    });
    req.on("error", (error) => (error.code === "ECONNRESET" || error.code === "EPIPE" ? null : reject(error)));
    for (const chunk of chunks) req.write(chunk);
    req.end();
  });
}

const ENV = () =>
  relayEnv({ GITHUB_TOKEN: "t", REPORT_REPO: "owner/reports", APP_KEY: "key", RATE_LIMIT_PER_MINUTE: "2" });
const HEADERS = { "Content-Type": "application/gzip", "X-Black-Day-Key": "key" };

test("stores a report through the Node server and answers health checks", async () => {
  await withServer(ENV(), async (port, github) => {
    const body = gzipSync(JSON.stringify(BUNDLE));
    const answer = await call(port, { headers: HEADERS, chunks: [body] });
    assert.equal(answer.status, 201);
    assert.equal(JSON.parse(answer.body).issue, 3);
    assert.ok(github.calls.includes("/issues"));
    const health = await call(port, { method: "GET", path: "/health" });
    assert.equal(health.status, 200);
    assert.equal(JSON.parse(health.body).configured, true);
  });
});

test("cuts off a body above the limit without reading it all", async () => {
  await withServer(ENV(), async (port, github) => {
    const declared = await call(port, {
      headers: { ...HEADERS, "Content-Length": String(MAX_BODY_BYTES + 1) },
    });
    assert.equal(declared.status, 413);
    const piece = Buffer.alloc(256 * 1024, 1);
    const streamed = await call(port, {
      headers: { ...HEADERS, "Transfer-Encoding": "chunked" },
      chunks: Array(8).fill(piece),
    });
    assert.equal(streamed.status, 413);
    assert.equal(github.calls.length, 0);
  });
});

test("limits reports per address", async () => {
  await withServer(ENV(), async (port) => {
    const body = gzipSync(JSON.stringify(BUNDLE));
    const statuses = [];
    for (let i = 0; i < 3; i++) statuses.push((await call(port, { headers: HEADERS, chunks: [body] })).status);
    assert.deepEqual(statuses, [201, 201, 429]);
  });
});

test("the memory limiter opens a new window after the period", async () => {
  let now = 0;
  const limiter = memoryLimiter(2, 60_000, () => now);
  const tries = async () => (await limiter.limit({ key: "a" })).success;
  assert.deepEqual([await tries(), await tries(), await tries()], [true, true, false]);
  assert.equal((await limiter.limit({ key: "b" })).success, true, "other addresses are separate");
  now = 60_000;
  assert.equal(await tries(), true);
});
