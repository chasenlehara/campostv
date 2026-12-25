#!/usr/bin/env node
// Bumps the build number, archives a signed Release build and uploads it to TestFlight.
// Needs the Apple account signed in under Xcode > Settings > Accounts.
// Usage: node scripts/testflight-upload.mjs
// Afterwards: commit the build-number bump in CamposTV.xcodeproj/project.pbxproj. See RELEASING.md.

import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = dirname(dirname(fileURLToPath(import.meta.url)));
const project = join(root, "CamposTV.xcodeproj");
const pbxproj = join(project, "project.pbxproj");

export function nextBuild(text) {
	const found = [...text.matchAll(/CURRENT_PROJECT_VERSION = (\d+);/g)].map((m) => Number(m[1]));
	if (found.length === 0) throw new Error("No CURRENT_PROJECT_VERSION in project.pbxproj");
	if (new Set(found).size > 1) throw new Error(`Build numbers disagree across configurations: ${found.join(", ")}`);
	return found[0] + 1;
}

export function withBuild(text, build) {
	return text.replace(/CURRENT_PROJECT_VERSION = \d+;/g, `CURRENT_PROJECT_VERSION = ${build};`);
}

function localDay() {
	const d = new Date();
	const pad = (n) => String(n).padStart(2, "0");
	return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}

function run(args) {
	execFileSync("xcodebuild", args, { stdio: "inherit" });
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
	const before = readFileSync(pbxproj, "utf8");
	const build = nextBuild(before);
	const version = before.match(/MARKETING_VERSION = ([^;]+);/)?.[1] ?? "1.0";
	writeFileSync(pbxproj, withBuild(before, build));
	console.log(`Build number set to ${build} (version ${version}).`);

	const derived = mkdtempSync(join(tmpdir(), "campostv-build-"));
	const archive = join(homedir(), "Library/Developer/Xcode/Archives", localDay(), `CamposTV-${version}-${build}.xcarchive`);

	run(["archive", "-project", project, "-scheme", "CamposTV", "-configuration", "Release",
		"-destination", "generic/platform=iOS", "-derivedDataPath", derived,
		"-archivePath", archive, "-allowProvisioningUpdates"]);
	run(["-exportArchive", "-archivePath", archive, "-exportPath", join(derived, "export"),
		"-exportOptionsPlist", join(root, "scripts/ExportOptions.plist"), "-allowProvisioningUpdates"]);

	console.log(`Uploaded ${version} (${build}). Archive: ${archive}`);
	console.log("Next: commit the build-number bump, then check the build on the TestFlight page (RELEASING.md).");
}
