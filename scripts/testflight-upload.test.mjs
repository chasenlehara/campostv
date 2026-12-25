import assert from "node:assert/strict";
import { test } from "node:test";
import { nextBuild, withBuild } from "./testflight-upload.mjs";

const sample = "CURRENT_PROJECT_VERSION = 2;\nMARKETING_VERSION = 1.0;\nCURRENT_PROJECT_VERSION = 2;\n";

test("next build is one more than the current build", () => {
	assert.equal(nextBuild(sample), 3);
});

test("every configuration gets the new build number", () => {
	assert.equal(withBuild(sample, 3), "CURRENT_PROJECT_VERSION = 3;\nMARKETING_VERSION = 1.0;\nCURRENT_PROJECT_VERSION = 3;\n");
});

test("configurations that disagree are refused", () => {
	assert.throws(() => nextBuild("CURRENT_PROJECT_VERSION = 2;\nCURRENT_PROJECT_VERSION = 5;\n"), /disagree/);
});

test("a project with no build number is refused", () => {
	assert.throws(() => nextBuild("MARKETING_VERSION = 1.0;\n"), /No CURRENT_PROJECT_VERSION/);
});
