// limits.json: one list of what works differently in Hush. The bundled copy
// and the published copy must be identical, valid and data only.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");

const BUNDLED = path.join(__dirname, "../../Hush/Resources/limits.json");
const PUBLISHED = path.join(__dirname, "../../docs/limits.json");
const GROUPS = ["Posting", "Comments", "Messages", "Alerts", "Account"];
const KEYS = ["confirmed", "contextual", "group", "id", "instead", "text", "title", "updated"];

test("limits: bundled and published limits.json are byte-identical", () => {
  assert.equal(fs.readFileSync(BUNDLED, "utf8"), fs.readFileSync(PUBLISHED, "utf8"));
  assert.ok(fs.readFileSync(BUNDLED).length <= 64 * 1024);
});

test("limits: schema version 1, every entry valid, ids unique", () => {
  const json = JSON.parse(fs.readFileSync(PUBLISHED, "utf8"));
  assert.equal(json.version, 1);
  assert.deepEqual(Object.keys(json).sort(), ["limits", "version"]);
  assert.ok(Array.isArray(json.limits) && json.limits.length <= 60);
  const ids = new Set();
  for (const e of json.limits) {
    assert.deepEqual(Object.keys(e).sort(), KEYS, e.id);
    assert.match(e.id, /^[a-z0-9][a-z0-9-]{0,39}$/);
    assert.ok(!ids.has(e.id), "duplicate id " + e.id);
    ids.add(e.id);
    assert.ok(GROUPS.includes(e.group), e.id + " group");
    for (const [k, max] of [["title", 80], ["text", 300]]) {
      assert.equal(typeof e[k], "string");
      assert.ok(e[k].length > 0 && e[k].length <= max, e.id + " " + k);
      assert.equal(e[k], e[k].trim());
      assert.doesNotMatch(e[k], /[<>\u0000-\u001f]/, e.id + " " + k + " is plain text");
    }
    assert.ok(["instagram", "safari", "none"].includes(e.instead), e.id + " instead");
    assert.equal(typeof e.contextual, "boolean");
    assert.equal(typeof e.confirmed, "boolean");
    assert.match(e.updated, /^\d{4}-\d{2}-\d{2}$/);
  }
});

test("limits: the confirmed entries Tony verified are present, unverified ones stay hidden", () => {
  const byId = Object.fromEntries(JSON.parse(fs.readFileSync(PUBLISHED, "utf8")).limits.map((e) => [e.id, e]));
  for (const id of ["reels-and-live", "story-extras", "close-friends-stories",
    "edit-comment", "calls", "app-only-chat", "late-alerts"]) assert.equal(byId[id]?.confirmed, true, id);
  for (const id of ["video-posts", "carousel-posts", "voice-notes", "pin-comments", "highlights"]) {
    assert.equal(byId[id]?.confirmed, false, id);
  }
  // tony (18 Dec): deleting your own comments works in Hush.
  assert.equal(byId["delete-own-comment"], undefined);
});

test("limits: Swift code only asks for ids that exist in limits.json", () => {
  const ids = new Set(JSON.parse(fs.readFileSync(PUBLISHED, "utf8")).limits.map((e) => e.id));
  const dir = path.join(__dirname, "../../Hush");
  for (const f of fs.readdirSync(dir).filter((x) => x.endsWith(".swift"))) {
    const src = fs.readFileSync(path.join(dir, f), "utf8");
    for (const m of src.matchAll(/(?:GoodToKnow\.post\(id:|GoodToKnowCard\(entryId:)\s*"([^"]+)"/g)) {
      assert.ok(ids.has(m[1]), f + " uses unknown limits id " + m[1]);
    }
  }
});
