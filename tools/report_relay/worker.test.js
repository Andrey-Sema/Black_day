// Run: node --test tools/report_relay/*.test.js (Node 20+). No network: GitHub is a fake.
import { test } from "node:test";
import assert from "node:assert/strict";
import { gzipSync } from "node:zlib";
import {
  handle,
  validate,
  filesFor,
  issueTitle,
  issueBody,
  sameKey,
  MAX_BODY_BYTES,
} from "./worker.js";

const ENV = { GITHUB_TOKEN: "t", REPORT_REPO: "owner/reports", APP_KEY: "key" };

function bundle(extra = {}) {
  return {
    schema: 1,
    build: "0.26.0",
    created: "2026-12-12T22:00:00",
    install: "a".repeat(32),
    summary: "manual",
    device: { os: "Android", model: "SM-G996B", os_version: "14" },
    report: { problems: ["manual", "tick 120 @everyone ```rm```"], tick: 120 },
    logs: { "black_day_2026-12-12T21-00-00.log": "line 1\nline 2\n" },
    ...extra,
  };
}

function post(body, headers = {}) {
  return new Request("https://relay.example/report", {
    method: "POST",
    headers: { "X-Black-Day-Key": "key", "Content-Type": "application/gzip", ...headers },
    body,
  });
}

function fakeGitHub({ conflicts = 0, issueStatus = 201, failAll = 0 } = {}) {
  const calls = [];
  let left = conflicts;
  const fetchImpl = async (url, init) => {
    const path = new URL(url).pathname.replace("/repos/owner/reports", "");
    const body = init.body ? JSON.parse(init.body) : undefined;
    calls.push({ method: init.method, path, body, auth: init.headers.Authorization });
    assert.ok(init.signal, "every GitHub call has a timeout");
    const json = (status, data) => new Response(JSON.stringify(data), { status });
    if (failAll) return json(failAll, { message: "nope" });
    if (path === "/git/blobs") return json(201, { sha: `blob${calls.length}` });
    if (path === "/git/ref/heads/main") return json(200, { object: { sha: "head" } });
    if (path === "/git/commits/head") return json(200, { tree: { sha: "tree0" } });
    if (path === "/git/trees") return json(201, { sha: "tree1" });
    if (path === "/git/commits") return json(201, { sha: "commit1" });
    if (path === "/git/refs/heads/main") {
      if (left-- > 0) return json(422, { message: "not a fast forward" });
      return json(200, {});
    }
    if (path === "/issues") return json(issueStatus, { number: 7 });
    return json(404, {});
  };
  return { calls, fetchImpl };
}

test("stores the report and the logs in one commit and opens an issue", async () => {
  const github = fakeGitHub();
  const response = await handle(post(gzipSync(JSON.stringify(bundle()))), ENV, github.fetchImpl);
  assert.equal(response.status, 201);
  const answer = await response.json();
  assert.equal(answer.issue, 7);
  assert.match(answer.id, /^reports\/\d{4}-\d\d-\d\d\/0\.26\.0-android-[0-9a-f]{8}$/);
  const blobs = github.calls.filter((call) => call.path === "/git/blobs");
  assert.equal(blobs.length, 2, "report.json and one log");
  const tree = github.calls.find((call) => call.path === "/git/trees").body;
  assert.deepEqual(
    tree.tree.map((entry) => entry.path.split("/").slice(3).join("/")),
    ["report.json", "logs/black_day_2026-12-12T21-00-00.log"],
  );
  assert.ok(github.calls.every((call) => call.auth === "Bearer t"));
  const issue = github.calls.find((call) => call.path === "/issues").body;
  assert.ok(!issue.title.includes("@"), "no mentions in the title");
  assert.ok(issue.body.includes("'''rm'''"), "a fence in a problem cannot close the block");
});

test("retries the branch update when another report moved it", async () => {
  const github = fakeGitHub({ conflicts: 2 });
  const response = await handle(post(gzipSync(JSON.stringify(bundle()))), ENV, github.fetchImpl);
  assert.equal(response.status, 201);
  assert.equal(github.calls.filter((call) => call.path === "/git/refs/heads/main").length, 3);
});

test("refuses strangers, wrong paths, garbage and oversized bodies", async () => {
  const github = fakeGitHub();
  const good = gzipSync(JSON.stringify(bundle()));
  assert.equal((await handle(post(good, { "X-Black-Day-Key": "no" }), ENV, github.fetchImpl)).status, 403);
  const wrong = new Request("https://relay.example/other", { method: "POST", body: good });
  assert.equal((await handle(wrong, ENV, github.fetchImpl)).status, 404);
  assert.equal((await handle(post(new Uint8Array([1, 2, 3])), ENV, github.fetchImpl)).status, 400);
  const big = new Uint8Array(MAX_BODY_BYTES + 1);
  assert.equal((await handle(post(big), ENV, github.fetchImpl)).status, 413);
  const bomb = gzipSync(Buffer.alloc(9 * 1024 * 1024, 32));
  assert.equal((await handle(post(bomb), ENV, github.fetchImpl)).status, 400);
  assert.equal(github.calls.length, 0, "nothing reached GitHub");
});

test("rate limit and missing configuration", async () => {
  const github = fakeGitHub();
  const limited = { ...ENV, RATE_LIMITER: { limit: async () => ({ success: false }) } };
  const good = gzipSync(JSON.stringify(bundle()));
  assert.equal((await handle(post(good), limited, github.fetchImpl)).status, 429);
  assert.equal((await handle(post(good), { APP_KEY: "key" }, github.fetchImpl)).status, 500);
});

test("validation and file names", () => {
  assert.equal(validate(bundle()), "");
  assert.notEqual(validate(bundle({ schema: 2 })), "");
  assert.notEqual(validate(bundle({ logs: { a: 1 } })), "");
  assert.notEqual(validate([]), "");
  const files = filesFor(bundle({ logs: { "../../etc/passwd": "x" } }), "reports/d/f");
  assert.equal(files[1].path, "reports/d/f/logs/__.._etc_passwd.log");
  assert.ok(!files[0].content.includes("line 1"), "logs are not repeated in report.json");
  assert.match(issueTitle(bundle()), /^\[report\] 0\.26\.0 · Android · SM-G996B: manual$/);
  assert.ok(issueBody(bundle(), "reports/d/f", "owner/reports").includes("tree/main/reports/d/f"));
});

// Runs fn with console.log/warn captured; returns the parsed JSON log lines.
async function captureLogs(fn) {
  const lines = [];
  const saved = [console.log, console.warn];
  console.log = console.warn = (line) => lines.push(line);
  try {
    await fn();
  } finally {
    [console.log, console.warn] = saved;
  }
  return lines.map((line) => JSON.parse(line));
}

test("health answers without a key and tells whether the relay is configured", async () => {
  const health = new Request("https://relay.example/health");
  const ok = await handle(health, ENV, fakeGitHub().fetchImpl);
  assert.equal(ok.status, 200);
  assert.deepEqual(await ok.json(), { ok: true, configured: true });
  const bare = await handle(new Request("https://relay.example/health"), {}, fakeGitHub().fetchImpl);
  assert.deepEqual(await bare.json(), { ok: true, configured: false });
});

test("refuses a body that is not gzip and a forged or empty key", async () => {
  const github = fakeGitHub();
  const good = gzipSync(JSON.stringify(bundle()));
  const json = post(good, { "Content-Type": "application/json" });
  assert.equal((await handle(json, ENV, github.fetchImpl)).status, 415);
  const noKey = new Request("https://relay.example/report", {
    method: "POST",
    headers: { "Content-Type": "application/gzip" },
    body: good,
  });
  assert.equal((await handle(noKey, ENV, github.fetchImpl)).status, 403);
  assert.ok(sameKey("key", "key"));
  assert.ok(!sameKey("ke", "key"));
  assert.ok(!sameKey("keyy", "key"));
  assert.ok(!sameKey(null, "key"));
  assert.equal(github.calls.length, 0);
});

test("the global limit holds whatever address the client claims", async () => {
  let left = 1;
  const env = { ...ENV, RATE_LIMITER_ALL: { limit: async ({ key }) => ({ success: key === "all" && left-- > 0 }) } };
  const good = gzipSync(JSON.stringify(bundle()));
  const github = fakeGitHub();
  assert.equal((await handle(post(good), env, github.fetchImpl, "1.1.1.1")).status, 201);
  assert.equal((await handle(post(good), env, github.fetchImpl, "2.2.2.2")).status, 429);
});

test("checks the fields of the bundle", () => {
  assert.notEqual(validate(bundle({ install: "../../x" })), "");
  assert.notEqual(validate(bundle({ build: "0.26 <b>" })), "");
  assert.notEqual(validate(bundle({ summary: "x".repeat(4097) })), "");
  assert.notEqual(validate(bundle({ device: { os: { nested: 1 } } })), "");
  assert.notEqual(validate(bundle({ device: Object.fromEntries([...Array(17).keys()].map((i) => [`k${i}`, i])) })), "");
  assert.notEqual(validate(bundle({ report: [] })), "");
  assert.notEqual(validate(bundle({ logs: { ["x".repeat(129)]: "" } })), "");
  assert.equal(validate(bundle({ install: undefined, summary: undefined })), "");
});

test("a stored report whose issue failed is not sent again", async () => {
  const github = fakeGitHub({ issueStatus: 500 });
  const good = gzipSync(JSON.stringify(bundle()));
  let response;
  const logs = await captureLogs(async () => {
    response = await handle(post(good), ENV, github.fetchImpl);
  });
  assert.equal(response.status, 201);
  assert.equal((await response.json()).issue, null);
  assert.equal(logs[0].issue_failed, true);
});

test("logs one line per request with the outcome and a hint, never the token or address", async () => {
  const good = gzipSync(JSON.stringify(bundle()));
  const env = { ...ENV, GITHUB_TOKEN: "secret-token-123" };
  const logs = await captureLogs(async () => {
    await handle(post(good), env, fakeGitHub().fetchImpl, "203.0.113.9");
    await handle(post(good), env, fakeGitHub({ failAll: 401 }).fetchImpl, "203.0.113.9");
    await handle(post(good, { "X-Black-Day-Key": "no" }), env, fakeGitHub().fetchImpl, "203.0.113.9");
  });
  assert.deepEqual(
    logs.map((line) => [line.outcome, line.status]),
    [["stored", 201], ["github_failed", 502], ["bad_key", 403]],
  );
  assert.equal(logs[0].build, "0.26.0");
  assert.equal(logs[0].os, "Android");
  assert.equal(logs[0].install, "aaaaaaaa");
  assert.match(logs[1].hint, /GITHUB_TOKEN/);
  const text = JSON.stringify(logs);
  assert.ok(!text.includes("secret-token-123"), "no token in the log");
  assert.ok(!text.includes("203.0.113.9"), "no address in the log");
  assert.ok(!text.includes("line 1"), "no log text in the log");
});

test("a GitHub that does not answer ends in 502, so the game retries later", async () => {
  const hang = async () => {
    const error = new Error("timed out");
    error.name = "TimeoutError";
    throw error;
  };
  let response;
  const logs = await captureLogs(async () => {
    response = await handle(post(gzipSync(JSON.stringify(bundle()))), ENV, hang);
  });
  assert.equal(response.status, 502);
  assert.equal(logs[0].hint, "GitHub did not answer");
});
