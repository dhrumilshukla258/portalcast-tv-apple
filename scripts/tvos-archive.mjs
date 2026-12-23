// Looks at the release archive for a real Apple TV that the build step made (kiln.toml, platform `archive`): is it
// what an upload needs, and how large are its parts? Says everything that is wrong, not only the first.
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";

const archive = path.join(process.env.CARGO_TARGET_DIR, "PortalCast.xcarchive");
const app = path.join(archive, "Products/Applications/PortalCast.app");
const binary = path.join(app, "PortalCast");

function run(command, ...args) {
  const done = spawnSync(command, args, { encoding: "utf8", maxBuffer: 64 << 20 });
  if (done.status !== 0) throw new Error(`${command} ${args.join(" ")}: ${done.error?.message ?? done.stderr}`);
  return done.stdout;
}

const problems = [];
const need = (isRight, problem) => { if (!isRight) problems.push(problem); };

const info = JSON.parse(run("/usr/bin/plutil", "-convert", "json", "-o", "-", path.join(app, "Info.plist")));
need(info.DTPlatformName === "appletvos", `built for ${info.DTPlatformName}, not for an Apple TV`);
need(info.CFBundleIcons?.CFBundlePrimaryIcon, "no app icon (AppIcon.brandassets)");
need(info.TVTopShelfImage?.TVTopShelfPrimaryImageWide, "no wide Top Shelf picture (AppIcon.brandassets)");
need(info.ITSAppUsesNonExemptEncryption === false, "ITSAppUsesNonExemptEncryption is missing");
need(/^\d+(\.\d+){1,2}$/.test(info.CFBundleShortVersionString), `version "${info.CFBundleShortVersionString}"`);
need(/^\d+(\.\d+){0,2}$/.test(info.CFBundleVersion), `build number "${info.CFBundleVersion}"`);
need(fs.existsSync(path.join(app, "PrivacyInfo.xcprivacy")), "PrivacyInfo.xcprivacy is not in the app");
need(run("/usr/bin/xcrun", "lipo", "-archs", binary).trim() === "arm64", "not arm64 alone");
need(fs.existsSync(path.join(archive, "dSYMs/PortalCast.app.dSYM")), "no dSYM: crash reports could not be read");
// The Top Shelf: in the app, and with the entry point that tvOS starts an extension at.
const shelf = path.join(app, "PlugIns/PortalCastTopShelf.appex");
const shelfBinary = path.join(shelf, "PortalCastTopShelf");
if (fs.existsSync(shelfBinary)) {
  const extension = JSON.parse(run("/usr/bin/plutil", "-convert", "json", "-o", "-", path.join(shelf, "Info.plist")));
  need(extension.NSExtension?.NSExtensionPointIdentifier === "com.apple.tv-top-shelf", "the Top Shelf extension does not say what it is");
  need(extension.CFBundleVersion === info.CFBundleVersion, "the Top Shelf extension has another build number than the app");
  need(/\bLC_MAIN\b/.test(run("/usr/bin/xcrun", "otool", "-l", shelfBinary)), "the Top Shelf extension has no entry point (LC_MAIN)");
  need(/\b_(?:TV|NS)ExtensionMain\b/.test(run("/usr/bin/xcrun", "nm", "-u", shelfBinary)), "the Top Shelf extension does not start at TVExtensionMain or NSExtensionMain");
} else problems.push("the Top Shelf extension is not in the app");
// What only App/Debug says. Longer than 15 letters: shorter words are not in the file as text.
const code = fs.readFileSync(binary);
for (const word of ["http://canned.invalid", "pictures.invalid"]) need(!code.includes(word), `debug code is in it ("${word}")`);

const files = fs.readdirSync(app, { recursive: true, withFileTypes: true }).filter((e) => e.isFile())
  .map((e) => path.join(e.parentPath, e.name)).map((file) => ({ name: path.relative(app, file), size: fs.statSync(file).size }))
  .sort((a, b) => b.size - a.size);
const kb = (bytes) => `${(bytes / 1024).toFixed(0).padStart(8)} KB`;
console.log(`PortalCast ${info.CFBundleShortVersionString} (${info.CFBundleVersion}), tvOS ${info.MinimumOSVersion} and later`);
console.log(`${kb(files.reduce((sum, f) => sum + f.size, 0))}  the app, ${files.length} files`);
console.log(`${kb(files.filter((f) => f.name.startsWith("PlugIns/")).reduce((sum, f) => sum + f.size, 0))}  of it the Top Shelf extension`);
for (const f of files.slice(0, 15)) console.log(`${kb(f.size)}  ${f.name}`);
console.log("\nThe program's segments:");
console.log(run("/usr/bin/xcrun", "size", "-m", binary).split("\n").filter((line) => /^Segment|^\s*Section \(?__(text|const|cstring|swift5_\w+|eh_frame|unwind_info)/.test(line)).join("\n"));
console.log(`Symbols left in it: ${run("/usr/bin/xcrun", "nm", "-U", binary).trim().split("\n").length}`);

for (const problem of problems) console.error(`WRONG: ${problem}`);
process.exitCode = problems.length ? 1 : 0;
