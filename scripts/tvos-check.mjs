// The app's tests day to day (kiln.toml, platform `tvos`): runs those whose code changed since they last passed.
// `tvos-all` runs every one, before a release. kiln has built them already (`build-for-testing`).
//
// The Swift files are cut into their outermost declarations. One reaches what it names, what that names, and so
// on; a type reaches its extensions, and who names a member that an extension adds to a type of Apple's reaches that extension.
// - A test class of AppTests runs again when anything it reaches changed.
// - A walk (a test of UITests) goes through the whole app, so it is tied to the pages it visits (WALKS) and to what
//   these name of the core.
// What passed is kept in $CARGO_TARGET_DIR, the one place kiln keeps between commits. What is left out is printed,
// and a round in which no test ran has failed. `--list` only prints what it would run, `--all` runs every test (`tvos-all`).
// The last lines say where the time went.
import { spawn, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { createInterface } from "node:readline";

process.chdir(path.resolve(import.meta.dirname, ".."));

/** Every walk starts at Home, among the tabs. */
const EVERY_WALK = ["App/*", "App/Components", "App/Debug", "App/Home", "App/Shell"];
/** The other pages a walk visits. A walk that is not in this list always runs; `null`: only in `tvos-all`. */
const WALKS = {
  testWhatAStartCosts: null, // a measurement
  testDownThroughTheRowsAndUpAgain: [],
  testARowKeepsItsPlace: [],
  testFocusComesBackFromATitle: ["App/Titles"],
  testThePlayerOpensAndCloses: ["App/Titles", "App/Player"],
  testASeriesAndItsEpisodes: ["App/Titles"],
  testSearchAndItsResults: ["App/Search"],
  testTheTitleMenu: ["App/Titles"],
  testSettings: ["App/Settings"],
  testSports: ["App/Sports", "App/Search"],
  testCastAndAPerson: ["App/People", "App/Titles"],
  testFilters: [],
  testCategories: ["App/Catalog"],
  testMyList: ["App/MyList"],
  testDownFromLiveTVReachesTheChannels: ["App/Live"],
  testVersionsAreOffered: [],
  testSeeAllAndBack: [],
  testAChipKeepsTheFocus: [],
  testBack: ["App/Live"],
};
const KEPT_PER_TEST = 8; // so going back to an earlier commit does not run its tests again

for (const page of [...EVERY_WALK, ...Object.values(WALKS).flatMap((pages) => pages ?? [])]) {
  if (!fs.existsSync(page.replace("/*", ""))) throw new Error(`${page} is not there any more: correct WALKS`);
}

const digest = (text) => createHash("sha256").update(text).digest("hex");
const words = (text) => new Set(text.match(/[A-Za-z_]\w*/g) ?? []);

function filesUnder(folder) {
  return fs.readdirSync(folder, { withFileTypes: true, recursive: true })
    .filter((e) => e.isFile() && e.name !== ".DS_Store")
    .map((e) => path.join(e.parentPath, e.name).split(path.sep).join("/"))
    .sort();
}

/** The text without comments, its strings blanked; and the strings, code between `\(` and `)` included. */
function lex(text) {
  let code = "";
  const strings = [];
  const stringEnd = (at) => {
    const [open, hashes, quotes] = /^(#*)("""|")/.exec(text.slice(at, at + 20));
    const close = quotes + hashes;
    let i = at + open.length;
    while (i < text.length && !text.startsWith(close, i)) {
      if (text.startsWith(`\\${hashes}(`, i)) {
        i += hashes.length + 2;
        for (let depth = 1; depth > 0 && i < text.length; i++) {
          if (text[i] === "(") depth++;
          else if (text[i] === ")") depth--;
          else if (text[i] === '"') i = stringEnd(i) - 1;
        }
      } else i += text.startsWith(`\\${hashes}`, i) ? hashes.length + 2 : 1;
    }
    return i + close.length;
  };
  const token = /\/\/[^\n]*|\/\*|#*"/g;
  let at = 0;
  for (let m; (m = token.exec(text)); at = token.lastIndex) {
    code += text.slice(at, m.index);
    if (m[0] === "/*") {
      const mark = /\/\*|\*\//g;
      mark.lastIndex = m.index + 2;
      for (let depth = 1; depth > 0; ) {
        const next = mark.exec(text);
        if (!next) throw new Error("a comment does not end");
        depth += next[0] === "/*" ? 1 : -1;
      }
      token.lastIndex = mark.lastIndex;
    } else if (!m[0].startsWith("//")) {
      token.lastIndex = stringEnd(m.index);
      strings.push({ at: code.length, text: text.slice(m.index, token.lastIndex) });
      code += '""';
    }
  }
  return { code: (code + text.slice(at)).replace(/^[ \t]*#(?:if|elseif|else|endif)\b.*$/gm, (line) => " ".repeat(line.length)), strings };
}

const DECLARATION = /^(?:@[\w.]+(?:\([^)]*\))?\s*)*(?:(?:public|private|fileprivate|internal|package|open|final|indirect|nonisolated|isolated|unowned|weak|lazy|static|prefix|postfix|infix|mutating|(?:nonisolated|private|fileprivate|public)\([\w]+\))\s+)*(class|struct|enum|actor|protocol|extension|func|let|var|typealias|import|operator|precedencegroup|macro)\b\s*([^\s:<({=]+)?/;

function read() {
  const nodes = []; // { file, name, kind, text, strings, uses }
  for (const file of ["App", "AppTests", "UITests", "PortalCastCore/Sources"].flatMap(filesUnder).filter((f) => f.endsWith(".swift"))) {
    const { code, strings } = lex(fs.readFileSync(file, "utf8").replaceAll("\r\n", "\n"));
    const starts = [];
    let depth = 0;
    let at = 0;
    let waits = -1; // where an attribute on its own line stands
    for (const line of code.split("\n")) {
      if (depth === 0) {
        const found = DECLARATION.exec(line);
        if (found) starts.push({ at: waits >= 0 ? waits : at, kind: found[1], name: found[2] });
        if (found) waits = -1;
        else if (/^@/.test(line) && waits < 0) waits = at;
      }
      for (const c of line) depth += "([{".includes(c) ? 1 : ")]}".includes(c) ? -1 : 0;
      at += line.length + 1;
    }
    if (depth !== 0) throw new Error(`${file}: a bracket is not closed`);
    starts.forEach((s, i) => {
      const to = starts[i + 1]?.at ?? code.length;
      const own = strings.filter((x) => x.at >= s.at && x.at < to).map((x) => x.text);
      if (s.kind !== "import") nodes.push({ file, kind: s.kind, name: s.name, text: code.slice(s.at, to), strings: own, uses: new Set() });
    });
  }
  const named = new Map();
  const add = (name, node) => named.set(name, (named.get(name) ?? new Set()).add(node));
  for (const n of nodes) if (n.kind !== "extension" && n.name) add(n.name, n);
  for (const n of nodes.filter((x) => x.kind === "extension")) {
    const head = n.text.slice(0, n.text.indexOf("{"));
    const ours = [...words(head.replace(/\bwhere\b[\s\S]*/, ""))].flatMap((w) => [...(named.get(w) ?? [])]).filter((x) => x.kind !== "extension");
    for (const type of ours) type.uses.add(n);
    if (named.has(n.name?.split(".")[0])) continue;
    for (const m of n.text.matchAll(/\b(?:func|var|let|case|subscript|init)\b\s*(\w+)?/g)) add(m[1] ?? n.name, n);
  }
  for (const n of nodes) {
    n.own = digest([n.text.replace(/\s+/g, " "), ...n.strings].join("\n"));
    for (const w of words([n.text, ...n.strings].join("\n"))) for (const to of named.get(w) ?? []) if (to !== n) n.uses.add(to);
  }
  return nodes;
}

const nodes = read();
// Not Swift: the project, its settings, pictures and sounds, and the way of testing itself.
const common = [...filesUnder("PortalCast.xcodeproj").filter((f) => !f.includes("xcuserdata")), ...filesUnder("Config"), ...filesUnder("App").filter((f) => !f.endsWith(".swift")),
  "PortalCastCore/Package.swift", "scripts/tvos-check.mjs"].map((f) => `${f} ${digest(fs.readFileSync(f))}`);

function reach(from, may = () => true) {
  const seen = new Set(from);
  for (const n of seen) for (const next of n.uses) if (may(next)) seen.add(next);
  return seen;
}
const keyOf = (from, may) => digest([...common, ...[...reach(from, may)].map((n) => n.own).sort()].join("\n"));

const tests = []; // { id, key, names }
for (const n of nodes.filter((x) => x.file.startsWith("AppTests/") && x.kind === "class" && /:\s*XCTestCase\b/.test(x.text))) {
  tests.push({ id: `PortalCastTests/${n.name}`, key: keyOf([n]), size: reach([n]).size, names: [...n.text.matchAll(/\bfunc (test\w*)/g)].map((m) => `PortalCastTests.${n.name} ${m[1]}`) });
}
const onPage = (file, pages) => pages.some((p) => (p.endsWith("/*") ? path.posix.dirname(file) === p.slice(0, -2) : file.startsWith(`${p}/`)));
for (const n of nodes.filter((x) => x.file.startsWith("UITests/") && x.kind === "class")) {
  // Each walk with its own text, and the help all of them use.
  const parts = n.text.split(/(?=\n {4}(?:\S.*\b)?func )/);
  const help = parts.filter((p) => !/\bfunc test/.test(p));
  for (const part of parts) {
    const name = /\bfunc (test\w*)/.exec(part)?.[1];
    if (!name) continue;
    const pages = WALKS[name] && [...EVERY_WALK, ...WALKS[name]];
    const visited = pages && nodes.filter((x) => onPage(x.file, pages));
    // Of the core what these pages name themselves; what lies deeper has the core's own tests (platform `core`).
    const core = pages && visited.flatMap((x) => [...x.uses]).filter((x) => x.file.startsWith("PortalCastCore/"));
    const strings = n.strings.filter((s) => !s.includes("\n")); // which walk a string belongs to is not known here
    tests.push({
      id: `PortalCastUITests/${n.name}/${name}`, names: [`PortalCastUITests.${n.name} ${name}`], size: Infinity, never: WALKS[name] === null,
      key: pages && digest([keyOf([...visited, ...core], () => false), part, ...help, ...strings].join("\n")),
    });
  }
}

const PASSED = path.join(process.env.CARGO_TARGET_DIR ?? "target", "passed-tvos-tests.json");
let passed = {};
try {
  passed = JSON.parse(fs.readFileSync(PASSED, "utf8"));
} catch {
  // no earlier round: everything runs
}
const all = process.argv.includes("--all");
let wanted = all ? tests : tests.filter((t) => !t.never && !passed[t.id]?.includes(t.key));
if (wanted.length === 0) wanted = [tests.reduce((a, b) => (b.size < a.size ? b : a))]; // never a round without a test
const left = tests.filter((t) => !wanted.includes(t));
const said = []; // for screens/tests.txt
const say = (line) => {
  said.push(line);
  console.log(line);
};
const short = (list) => list.map((t) => t.id.split("/").at(-1)).join(" ");
say(`To run: ${wanted.length} of ${tests.length} (test classes and walks): ${short(wanted)}`);
const known = left.filter((t) => !t.never);
if (known.length) say(`LEFT OUT, passed before with the same code: ${short(known)}`);
const never = left.filter((t) => t.never);
if (never.length) say(`LEFT OUT, only in tvos-all: ${short(never)}`);
if (process.argv.includes("--list")) process.exit(0);

const DEVICE = "Apple TV 4K (4th generation)"; // as in kiln.toml, which starts it while the app is built
const TARGET = process.env.CARGO_TARGET_DIR ?? "target";
const marks = [["", Date.now()]];
const mark = (what) => marks.push([what, Date.now()]);
const simctl = (...args) => spawnSync("/usr/bin/xcrun", ["simctl", ...args], { stdio: "ignore", timeout: 180_000 });

simctl("bootstatus", DEVICE, "-b"); // starts it when it is not; xcodebuild says what is wrong when this fails
mark("simulator ready");
// Only the last round's: each is as large as its logs.
const RESULT = path.join(TARGET, "tvos.xcresult");
for (const old of [RESULT, path.join(TARGET, "xcode/Logs/Test")]) fs.rmSync(old, { recursive: true, force: true });

const seen = new Map();
const took = [];
const child = spawn("/usr/bin/xcodebuild", [
  "test-without-building", "-project", "PortalCast.xcodeproj", "-scheme", "PortalCast",
  "-destination", `platform=tvOS Simulator,name=${DEVICE}`, "-derivedDataPath", path.join(TARGET, "xcode"), "-resultBundlePath", RESULT,
  ...(all ? [] : wanted.map((t) => `-only-testing:${t.id}`)),
], { stdio: ["ignore", "pipe", "inherit"] });
createInterface({ input: child.stdout }).on("line", (line) => {
  console.log(line);
  const m = /Test Case '-\[(\S+ \S+)\]' (passed|failed|skipped)(?: \(([\d.]+) seconds\))?/.exec(line);
  if (m) seen.set(m[1], m[2] === "skipped" ? "passed" : m[2]);
  if (m?.[3]) took.push([Number(m[3]), m[1].replace(/^\w+\./, "")]);
  const bundle = /^Test Suite '(\w+)\.xctest' (started|passed|failed)/.exec(line);
  if (bundle) mark(bundle[2] === "started" ? `${bundle[1]} installed and started` : bundle[1]);
});
child.on("error", (error) => {
  console.error(error.message);
  process.exitCode = 1;
});
child.on("close", (code) => {
  mark("result written");
  simctl("shutdown", DEVICE);
  mark("simulator stopped");
  for (const t of wanted) {
    if (t.key && t.names.every((name) => seen.get(name) === "passed")) passed[t.id] = [t.key, ...(passed[t.id] ?? []).filter((k) => k !== t.key)].slice(0, KEPT_PER_TEST);
  }
  fs.mkdirSync(path.dirname(PASSED), { recursive: true });
  fs.writeFileSync(PASSED, JSON.stringify(passed));
  const silent = wanted.flatMap((t) => t.names).filter((name) => !seen.has(name));
  if (silent.length) say(`Chosen but not run: ${silent.join(", ")}`);
  const failed = [...seen].filter(([, how]) => how === "failed").map(([name]) => name);
  const seconds = marks.slice(1).map(([what, at], i) => `${what} ${((at - marks[i][1]) / 1000).toFixed(1)} s`);
  say(`TIMES: ${seconds.join(", ")}`);
  say(`Longest: ${took.sort((a, b) => b[0] - a[0]).slice(0, 10).map(([s, name]) => `${name} ${s.toFixed(1)} s`).join(", ")}`);
  const bytes = fs.existsSync(RESULT) ? fs.readdirSync(RESULT, { withFileTypes: true, recursive: true }).filter((e) => e.isFile())
    .reduce((sum, e) => sum + fs.statSync(path.join(e.parentPath, e.name)).size, 0) : 0;
  say(`The result takes ${(bytes / 1e6).toFixed(0)} MB`);
  say(`${seen.size - failed.length} passed, ${failed.length} failed${failed.length ? `: ${failed.join(", ")}` : ""}; left out: ${left.length} of ${tests.length} test classes and walks`);
  fs.mkdirSync("screens", { recursive: true });
  fs.writeFileSync("screens/tests.txt", `${said.join("\n")}\n`);
  if (code !== 0 || failed.length || silent.length || seen.size === 0) process.exitCode = 1;
});
