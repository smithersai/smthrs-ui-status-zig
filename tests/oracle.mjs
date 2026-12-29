import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { isDeepStrictEqual } from "node:util";
import * as gui from "./reference/gui/status.ts";
import * as smithers from "./reference/smithers/status.ts";

assert.equal(process.argv.length, 3, "usage: node tests/oracle.mjs <ui-status>");
const driver = process.argv[2];
const sources = { gui, smithers };
const operations = [
  "normalizeStatus", "statusClass", "hasStatusTone",
  "statusColor", "formatStatus", "isTerminalRunStatus",
];
const seed = 0x57a715;
let state = seed;
function below(n) {
  state ^= state << 13;
  state ^= state >>> 17;
  state ^= state << 5;
  return (state >>> 0) % n;
}
const pick = items => items[below(items.length)];

// statusColors contains every named status plus class keys. Some of those
// keys have no explicit tone when used as a status. Exercise both meanings.
const keys = Object.keys(gui.statusColors);
assert.deepEqual(Object.keys(smithers.statusColors), keys);
assert.equal(keys.length, 67);
assert.notDeepEqual(gui.statusColors, smithers.statusColors);
const inputs = new Set([undefined, null, "", " ", "\r\n", "-", "--", "_", "__"]);
for (const name of [...keys, ...Object.getOwnPropertyNames(Object.prototype)]) {
  const upper = name.toUpperCase();
  const mixed = [...name].map((ch, i) => i % 2 ? ch : ch.toUpperCase()).join("");
  inputs.add(name).add(upper).add(mixed).add(name.replaceAll("-", "_"));
  inputs.add(" \t" + mixed.replaceAll("-", "_") + "\n\u00a0");
  inputs.add(upper.replaceAll("-", "_")).add(name + "!").add("x_" + name);
}

const whitespace = "\t\n\v\f\r \u00a0\u1680\u2028\u2029\u202f\u205f\u3000\ufeff"
  + Array.from({ length: 11 }, (_, i) => String.fromCharCode(0x2000 + i)).join("");
for (const ch of whitespace + "\u0085\u180e\u200b\u2060") {
  inputs.add(ch + "COMPLETED").add("waiting_quota" + ch).add(ch).add("in" + ch + "progress");
}
for (const status of [
  "ALMOST_DONE", "succeeded--with--failures", "succeeded WITH failures", "not-a-status",
  "waiting-", "WAITING__", "Waiting___For_Task", "WAITING_未知", "waiting-new-thing",
  "waiting\0", "waiting -timer", "waiting_ timer", "waitings", "awaiting-new", "unknown_",
  "_ok_", " _ ", " run  NOW ", "prototype", "toString", "constructor", "__proto__",
  "\\\"-a\nb-\t", "\0-test\0", "école_dÉJÀ-vu", "e\u0301-Cafe\u0301", "ВОЙТИ", "שלום",
  "한글_世界", "🧭_🧑🏽‍💻_東京", "K", "oK", "WORKING", "İ", "ı", "I_İ_I\u0307_ı",
  "ßeta_ẞETA", "ﬃ-ﬄ-ﬁ", "Σ-ΟΣ-ΟΣΑ", "Σ\u0301Σ\u0301", "ς-σ-Σ", "ΣΣΣ",
  "A'Σ", "AΣ'Z", "AΣ\u0301", "AΣ\u0301B", "a_Σ", "𐐀_𐐨", "ǅungla", "Ǆ-ǅ-ǆ",
]) inputs.add(status);

// Deterministic composites cover separator runs, internal whitespace, embedded
// control characters and case changes both before and after a status boundary.
const fragments = [
  ...keys, ...Object.getOwnPropertyNames(Object.prototype), "", "\0", "\n", " \t", "🌅",
  "A", "Σ", "İ", "ß", "µ", "ẞ", "é", "\u0301", "𐐀", "ع", "位置", "WAITING", "0", "\"", "\\",
];
for (let i = 0; i < 512; i++) {
  let status = i % 4 === 0 ? "WAITING_" : "";
  for (let j = 1 + below(6); j > 0; j--) {
    const part = pick(fragments);
    status += below(2) ? part : part.toUpperCase();
    status += pick(["", "", "-", "_", "__", " ", pick(whitespace)]);
  }
  inputs.add(status);
}

// Include every case-changing scalar as its own status. formatStatus sees
// a UTF-16 code unit at the start of each word, even for non-BMP initials.
// Final sigma depends on the surrounding Cased and Case_Ignorable properties,
// which also cover characters without upper/lower mappings.
const sigmaContexts = [];
const caseContext = /[\p{Cased}\p{Case_Ignorable}]/u;
let changing = 0;
for (let cp = 0; cp <= 0x10ffff; cp++) {
  if (cp >= 0xd800 && cp <= 0xdfff) continue;
  const ch = String.fromCodePoint(cp);
  if (ch !== ch.toLowerCase() || ch !== ch.toUpperCase()) {
    inputs.add(ch);
    changing++;
  }
  if (caseContext.test(ch)) sigmaContexts.push(ch + "Σ-AΣ" + ch + "-A" + ch + "Σ-AΣ" + ch + "A");
}
assert.ok(changing > 2900 && sigmaContexts.length > changing);
console.log("Node", process.version, "Unicode", process.versions.unicode,
  changing, "case-changing scalars and", sigmaContexts.length, "sigma contexts");

const cases = [];
for (const [producer, ref] of Object.entries(sources)) {
  assert.equal(keys.filter(ref.hasStatusTone).length, 63);
  assert.equal(keys.filter(ref.isTerminalRunStatus).length, 18);
  // The frozen lookup is prototype-free. Compare its serialized own entries.
  cases.push([{ producer, op: "statusColors" }, { ...ref.statusColors }]);
  for (const status of inputs) {
    for (const op of operations) {
      // JSON.stringify omits undefined. Explicit null stays on the wire.
      cases.push([{ producer, op, status }, ref[op](status)]);
    }
  }
  for (const status of sigmaContexts) {
    for (const op of ["normalizeStatus", "formatStatus"]) {
      cases.push([{ producer, op, status }, ref[op](status)]);
    }
  }
}

const MiB = 1024 * 1024;
let invocations = 0;
function run(input, status = 0, args = []) {
  invocations++;
  const child = spawnSync(driver, args, { input, maxBuffer: 8 * MiB, timeout: 15000 });
  if (child.error) throw child.error;
  assert.equal(child.status, status, "driver exited with " + (child.signal ?? child.status) + "\n" + child.stderr);
  if (status) {
    assert.equal(child.stdout.length, 0);
    assert.ok(child.stderr.length);
    return;
  }
  const output = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(child.stdout));
  assert.ok(Array.isArray(output));
  return output;
}

const start = performance.now();
console.log("seed", seed.toString(16), inputs.size, "inputs per helper per source");
// Alternate producers, aliases and operations across batch boundaries.
for (let i = cases.length - 1; i > 0; i--) {
  const j = below(i + 1);
  [cases[i], cases[j]] = [cases[j], cases[i]];
}
const ok = value => ({ ok: true, value });
let mismatches = 0;
for (let i = 0; i < cases.length; i += 256) {
  const batch = cases.slice(i, i + 256);
  const results = run(JSON.stringify(batch.map(([request]) => request)));
  assert.equal(results.length, batch.length);
  batch.forEach(([request, value], index) => {
    if (request.op === "statusColors" && results[index].ok) {
      assert.deepEqual(Object.keys(results[index].value), keys, "alias enumeration order");
    }
    if (isDeepStrictEqual(results[index], ok(value))) return;
    if (++mismatches <= 8) console.error("mismatch", JSON.stringify({ request, value, actual: results[index] }));
  });
}
assert.equal(mismatches, 0, mismatches + " CLI mismatches");
console.log("PASS", cases.length, "comparisons across both packages, including 63 names, 18 terminal statuses and 67 aliases each");

// CLI-only framing, input bounds and recovery after invalid individual items.
const good = { producer: "gui", op: "formatStatus", status: "waiting_timer" };
const expected = ok(gui.formatStatus(good.status));
assert.deepEqual(run("[]"), []);
assert.deepEqual(run(JSON.stringify(Array(256).fill(good))), Array(256).fill(expected));
run(JSON.stringify(Array(257).fill(good)), 2);
run("[]", 2, ["extra"]);
for (const raw of ["", "[", "null", "{}", "[] []", '[{"op":"a","op":"b"}]']) run(raw, 2);
// A valid supplementary character on the wire uses a UTF-16 surrogate pair.
const pair = '[{"producer":"gui","op":"formatStatus","status":"\\uD801\\uDC00"}]';
assert.deepEqual(run(pair), [ok(gui.formatStatus("𐐀"))]);
run(pair.replace("\\uDC00", ""), 2);
run(pair.replace("\\uD801", ""), 2);
run(Buffer.concat([Buffer.from('["'), Buffer.from([0xc3, 0x28]), Buffer.from('"]')]), 2);
function nested(depth) {
  let extra = '\\"' + "[{".repeat(80);
  for (let level = 2; level < depth; level++) extra = [extra];
  return JSON.stringify([{ ...good, extra }]);
}
assert.deepEqual(run(nested(64)), [expected]);
run(nested(65), 2);

// The bound applies to encoded input, including the JSON envelope. A single
// word or hundreds of thousands of initials can expand beyond it on output.
const encode = status => JSON.stringify([{ ...good, status }]);
const room = MiB - Buffer.byteLength(encode(""));
for (const unit of ["é", "İ", "a-", "ῒ-"]) {
  const bytes = Buffer.byteLength(unit);
  const payload = unit.repeat(Math.floor(room / bytes)) + "x".repeat(room % bytes);
  const full = encode(payload);
  assert.equal(Buffer.byteLength(full), MiB);
  const results = run(full);
  assert.equal(results.length, 1);
  assert.ok(isDeepStrictEqual(results[0], ok(gui.formatStatus(payload))), "1 MiB of " + unit);
  if (unit === "é") run(full + " ", 2);
}

const bad = [
  [null, "ExpectedRequest"], [false, "ExpectedRequest"], [[], "ExpectedRequest"],
  [{}, "UnknownProducer"], [{ producer: 0 }, "UnknownProducer"],
  [{ ...good, producer: "GUI" }, "UnknownProducer"],
  [{ producer: "gui" }, "UnknownOperation"], [{ ...good, op: null }, "UnknownOperation"],
  [{ ...good, op: "status" }, "UnknownOperation"],
  ...operations.flatMap(op => [false, 0, {}, []].map(status => [{ ...good, op, status }, "ExpectedString"])),
];
assert.deepEqual(run(JSON.stringify([good, ...bad.map(([request]) => request), good])), [
  expected, ...bad.map(([, message]) => ({ ok: false, error: "TypeError", message })), expected,
]);
console.log("PASS CLI framing, exact byte, depth and batch limits and isolated errors");
console.log(invocations, "invocations in", Math.round(performance.now() - start), "ms");
