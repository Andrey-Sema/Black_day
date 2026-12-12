// Run: node --test tools/report_relay/*.test.js (Node 20+). No network: GitHub is a fake.
import { test } from "node:test";
import assert from "node:assert/strict";
import { gzipSync } from "node:zlib";
import { handle, validate, filesFor, issueTitle, issueBody, MAX_BODY_BYTES } from "./worker.js";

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

function fakeGitHub({ conflicts = 0 } = {}) {
  const calls = [];
  let left = conflicts;
  const fetchImpl = async (url, init) => {
    const path = new URL(url).pathname.replace("/repos/owner/reports", "");
    const body = init.body ? JSON.parse(init.body) : undefined;
    calls.push({ method: init.method, path, body, auth: init.headers.Authorization });
    const json = (status, data) => new Response(JSON.stringify(data), { status });
    if (path === "/git/blobs") return json(201, { sha: `blob${calls.length}` });
    if (path === "/git/ref/heads/main") return json(200, { object: { sha: "head" } });
    if (path === "/git/commits/head") return json(200, { tree: { sha: "tree0" } });
    if (path === "/git/trees") return json(201, { sha: "tree1" });
    if (path === "/git/commits") return json(201, { sha: "commit1" });
    if (path === "/git/refs/heads/main") {
      if (left-- > 0) return json(422, { message: "not a fast forward" });
      return json(200, {});
    }
    if (path === "/issues") return json(201, { number: 7 });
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
