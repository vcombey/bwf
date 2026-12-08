import assert from "node:assert/strict";
import { spawn, execFileSync } from "node:child_process";
import { once } from "node:events";
import { randomUUID } from "node:crypto";
// Use the installed client to exercise continuation frames and the Origin header.
import { WebSocket } from "../node_modules/ws/wrapper.mjs";

const executable = process.argv[2];
const db = process.env.DATABASE_URL;
assert(executable && db, "Expected the LiveViews executable and DATABASE_URL");

const listener = Bun.listen({ hostname: "127.0.0.1", port: 0, socket: { data() {} } });
const { port } = listener;
listener.stop();
const origin = `http://127.0.0.1:${port}`;
const sockets = [];
const slug = randomUUID().replaceAll("-", "");
const anchor = randomUUID();
const conditional = "/conditional?slug=" + slug;
const server = spawn(executable.endsWith(".js") ? "bun" : executable, executable.endsWith(".js") ? [executable] : [],
  { env: { ...process.env, BWF_TEST_PORT: String(port) }, stdio: ["ignore", "pipe", "pipe"] });
let log = "";
for (const stream of [server.stdout, server.stderr]) stream.on("data", data => { log += data; });

function sql(query) {
  return execFileSync(process.env.BWF_TEST_PSQL || "psql",
    ["-XAt", "--set=ON_ERROR_STOP=1", "--dbname", db, "--command", query], { encoding: "utf8" }).trim();
}

async function until(probe, message) {
  const deadline = Date.now() + 10_000;
  while (!probe()) {
    assert(Date.now() < deadline && server.exitCode === null, message);
    await Bun.sleep(30);
  }
}

let cookie = "";
async function snapshot(path, headers = {}) {
  const response = await fetch(origin + path, { headers: {Cookie: cookie, ...headers}, signal: AbortSignal.timeout(5000) });
  assert.equal(response.status, 200);
  cookie = response.headers.getSetCookie()[0]?.split(";")[0] || cookie;
  const hashes = {};
  // HTMLRewriter reads the original attributes without evaluating the fixture's scripts.
  const rewriter = new HTMLRewriter().on("[data-bwf-snapshot]", {
    element(element) {
      hashes[element.getAttribute("id") || element.getAttribute("name")] = [element.getAttribute("data-bwf-subscription"), element.getAttribute("data-bwf-snapshot")];
    },
  });
  await rewriter.transform(response).text();
  return hashes;
}

async function open(session = cookie) {
  const socket = new WebSocket(origin.replace("http", "ws") + "/_bwf/live", ["bwf3"], { origin, headers: {Cookie: session} });
  sockets.push(socket);
  const messages = [];
  socket.on("message", frame => messages.push(String(frame)));
  socket.on("error", () => socket.terminate());
  await once(socket, "open", { signal: AbortSignal.timeout(5000) });
  return { socket, messages };
}

function subscribe({ socket }, key, [token, hash], baseline = hash) {
  const command = ["+" + key, token, baseline].join("\n");
  socket.send(command.slice(0, 3), { fin: false });
  socket.send(command.slice(3), { fin: true });
}

async function receive({ messages }, ...expected) {
  const result = {};
  for (const _ of expected) {
    await until(() => messages.length > 0, "Expected subscription update " + expected.join(", "));
    const [, key, status, html] = messages.shift().match(/^([^\n]+)\n([^\n]+)\n([\s\S]*)$/);
    assert(expected.includes(key) && !(key in result), "Unexpected or duplicate subscription " + key);
    result[key] = [status, html];
  }
  return result;
}

async function quiet({ messages }) {
  await Bun.sleep(250);
  assert.equal(messages.length, 0, "Unexpected HTML push");
}

function renders(name) {
  return log.split("render " + name + "\n").length - 1;
}

function insertArticle(key) {
  sql(`insert into articles(id,slug,author_id,title,body) values ('${key}','${key}','${slug}','Live','Text')`);
}

let savedUser = false;
try {
  await until(() => log.includes("server.listening"), "LiveViews fixture did not listen");
  sql(`insert into users(id,email,password_hash) values ('${slug}', '${slug}@test.invalid', 'fixture')`);
  savedUser = true;
  insertArticle(anchor);
  sql(`insert into article_comments(article_id,author_id,body) values ('${anchor}','${slug}','Anchor')`);

  // Confirm origin validation independently from the WebSocket client's handshake.
  const denied = await fetch(origin + "/_bwf/live", {
    headers: {
      Connection: "Upgrade", Upgrade: "websocket", Origin: "https://other.invalid",
      "Sec-WebSocket-Version": "13", "Sec-WebSocket-Protocol": "bwf3",
      "Sec-WebSocket-Key": "dGhlIHNhbXBsZSBub25jZQ==",
    },
    signal: AbortSignal.timeout(5000),
  });
  assert.equal(denied.status, 403);

  const initial = await snapshot("/");
  assert.deepEqual(Object.keys(initial), ["bwf-auto-refresh"], "Inline fragments belong to the page GET");
  const firstConnection = await open();
  const firstRenders = [renders("comments"), renders("articles")];
  subscribe(firstConnection, "1", initial["bwf-auto-refresh"]);
  await quiet(firstConnection);
  assert.deepEqual([renders("comments"), renders("articles")], firstRenders, "A clean cold GET renders just once");
  firstConnection.socket.close();
  const comments = (await snapshot("/comments"))["bwf-refresh-contents"];
  const articles = (await snapshot("/articles")).articles;
  const live = await open();
  subscribe(live, "1", comments);
  subscribe(live, "2", articles);
  subscribe(live, "3", (await snapshot(conditional)).conditional);
  subscribe(live, "4", ["0".repeat(64), "-"]);
  assert.deepEqual((await receive(live, "4"))["4"], ["expired", ""]);
  const other = await open("");
  subscribe(other, "1", articles);
  assert.deepEqual((await receive(other, "1"))["1"], ["expired", ""]);
  await until(() => sql("select 1 from pg_stat_activity where query='LISTEN bwf_table_changed'"), "Database listener did not start");
  await quiet(live);

  const views = ["comments", "articles", "conditional"];
  const counts = views.map(renders);
  sql("begin; update articles set body=body where false; rollback");
  await quiet(live);
  assert.deepEqual(views.map(renders), counts);
  sql(`update article_comments set body=body where article_id='${anchor}'`);
  await until(() => renders("comments") > counts[0], "Tracked table did not wake its action");
  await quiet(live);
  assert.equal(renders("articles"), counts[1]);
  assert(renders("conditional") > counts[2], "An explicitly watched table wakes the action even when the branch did not read it");

  insertArticle(slug);
  const updates = await receive(live, "2", "3");
  assert(updates["2"][1].includes('data-bwf-refresh="outer"'));
  const enabled = updates["3"][1];
  assert(!enabled.includes(">off<"));
  const previousArticles = renders("articles");
  sql(`insert into article_comments(article_id,author_id,body) values ('${anchor}','${slug}','Live')`);
  const comment = await receive(live, "1", "3");
  assert(comment["1"][1].includes("bwf-refresh-contents"));
  assert.notEqual(comment["3"][1], enabled);
  assert.equal(renders("articles"), previousArticles);
  sql(`delete from articles where id='${slug}'`);
  assert((await receive(live, "2", "3"))["3"][1].includes(">off<"));
  const previousConditional = renders("conditional");
  sql(`update article_comments set body=body where article_id='${anchor}'`);
  await quiet(live);
  assert(renders("conditional") > previousConditional);

  live.socket.send("-1");
  subscribe(live, "5", articles, "-");
  assert((await receive(live, "5"))["5"][1].includes("data-bwf-refresh"));
  sql(`insert into article_comments(article_id,author_id,body) values ('${anchor}','${slug}','Offline')`);
  await quiet(live);
  live.socket.close();
  const resumed = await open();
  subscribe(resumed, "6", comments);
  subscribe(resumed, "7", articles, "-");
  assert((await receive(resumed, "6", "7"))["6"][1].includes("bwf-refresh-contents"));

  const selected = "/selected?slug=" + anchor;
  const selectedSnapshot = (await snapshot(selected))["bwf-auto-refresh"];
  assert.match(selectedSnapshot[1], /^[0-9a-f]{64}$/);
  const ordinary = await fetch(origin + selected, { headers: { "X-Bwf-Refresh-Changes": "[]" } });
  assert.equal(ordinary.status, 200, "A browser cannot set the internal changes header");
  const filtered = await open();
  const beforeAttach = renders("selected");
  sql(`update users set email=email where id='${slug}'`);
  await Bun.sleep(150); // Deliver the undeclared write between the GET and attachment.
  subscribe(filtered, "8", selectedSnapshot);
  await quiet(filtered);
  assert.equal(renders("selected"), beforeAttach, "A valid first GET should retain its explicit table list without re-rendering");
  const beforeUnrelated = renders("selected");
  const entries = () => log.split("enter selected").length;
  const beforeUser = entries();
  sql(`update users set email=email where id='${slug}'`);
  await quiet(filtered);
  assert.equal(entries(), beforeUser, "An undeclared table read inside the block must not even replay the GET");
  assert.equal(renders("selected"), beforeUnrelated);
  sql(`insert into articles(id,slug,author_id,title,body) values ('${slug}','${slug}','${slug}','Wide',repeat('x',12000))`);
  await quiet(filtered);
  assert.equal(renders("selected"), beforeUnrelated, "The predicate must get the complete stored row above the NOTIFY size limit");
  sql(`insert into article_comments(article_id,author_id,body) values ('${slug}','${slug}','Unrelated')`);
  await quiet(filtered);
  assert.equal(renders("selected"), beforeUnrelated, "The predicate must also reject unrelated rows from the other table");
  sql(`insert into article_comments(article_id,author_id,body) values ('${anchor}','${slug}','Hide article')`);
  assert.match((await receive(filtered, "8"))["8"][1], /<body[^>]*>[\s\S]*>0<\/body>/);
  sql(`delete from article_comments where article_id='${anchor}' and body='Hide article'`);
  assert.match((await receive(filtered, "8"))["8"][1], /<body[^>]*>[\s\S]*>1<\/body>/);

  // Check both sides of the UPDATE, then ensure a skipped event kept the reads.
  sql(`update articles set slug='${anchor}-moved' where id='${anchor}'`);
  assert.match((await receive(filtered, "8"))["8"][1], /<body[^>]*>[\s\S]*>0<\/body>/);
  sql(`update articles set slug='${anchor}' where id='${anchor}'`);
  assert.match((await receive(filtered, "8"))["8"][1], /<body[^>]*>[\s\S]*>1<\/body>/);
  const beforeUnknown = renders("selected");
  sql("select pg_notify('bwf_table_changed', 'articles')");
  await until(() => renders("selected") > beforeUnknown, "Unknown change did not rerender");
  await quiet(filtered);
  const beforeExpired = renders("selected");
  sql("select pg_notify('bwf_table_changed', 'articles' || chr(10) || '@9223372036854775807')");
  await until(() => renders("selected") > beforeExpired, "Missing change reference did not rerender");
  await quiet(filtered);

  const beforeCommit = (await snapshot(selected))["bwf-auto-refresh"];
  sql(`update articles set slug='${anchor}-moved' where id='${anchor}'`);
  await receive(filtered, "8");
  const catchup = await open();
  subscribe(catchup, "9", beforeCommit);
  assert.match((await receive(catchup, "9"))["9"][1], /<body[^>]*>[\s\S]*>0<\/body>/);
  const protectedLive = await open();
  const protectedSnapshot = (await snapshot("/protected?slug=" + anchor + "-moved", {"X-Report-View": "reader"}))["bwf-auto-refresh"];
  subscribe(protectedLive, "10", protectedSnapshot, "-");
  assert.match((await receive(protectedLive, "10"))["10"][1], /<body/);
  sql(`update articles set slug='${anchor}' where id='${anchor}'`);
  assert.deepEqual((await receive(protectedLive, "10"))["10"], ["auth", ""], "Revoked access must stop HTML delivery");
  console.log("PASS server-held GET headers, session-bound subscriptions and authorization on replay");
  console.log("PASS controller opt-in, first GET reuse, commit before attach, typed old/new filters across tables, irrelevant and unknown changes");
  console.log("PASS one WebSocket, addressed HTML, per-scope errors and removal, rollback, explicit tables and reconnect");
} catch (error) {
  console.error(log);
  throw error;
} finally {
  for (const socket of sockets) socket.terminate();
  server.kill();
  if (savedUser) sql(`delete from users where id='${slug}'`);
}
