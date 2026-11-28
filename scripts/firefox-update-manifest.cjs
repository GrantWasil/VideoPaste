"use strict";

const assert = require("node:assert/strict");
const { execFileSync } = require("node:child_process");
const { createHash } = require("node:crypto");
const { readFileSync } = require("node:fs");
const { basename } = require("node:path");
const expectedManifest = require("../firefox-extension/manifest.json");

const [xpiPath, previousPath] = process.argv.slice(2);
assert.ok(xpiPath, "Pass the signed release XPI and, if present, the existing feed.");
const manifest = JSON.parse(
  execFileSync("unzip", ["-p", xpiPath, "manifest.json"], { encoding: "utf8" })
);
const gecko = manifest.browser_specific_settings.gecko;
const expectedGecko = expectedManifest.browser_specific_settings.gecko;
assert.equal(manifest.version, expectedManifest.version);
assert.equal(gecko.id, expectedGecko.id);
assert.equal(gecko.update_url, expectedGecko.update_url);
assert.equal(gecko.strict_min_version, expectedGecko.strict_min_version);
const { version } = manifest;
const filename = `videopaste-firefox-${version}.xpi`;
assert.equal(basename(xpiPath), filename);
const signatures = execFileSync("unzip", ["-Z1", xpiPath], { encoding: "utf8" });
assert.ok(signatures.split("\n").includes("META-INF/mozilla.rsa"), "Expected a Mozilla-signed XPI.");

const entry = {
  version,
  update_link: `${expectedManifest.homepage_url}/releases/download/v${version}/${filename}`,
  update_hash: `sha256:${createHash("sha256").update(readFileSync(xpiPath)).digest("hex")}`,
  applications: { gecko: { strict_min_version: gecko.strict_min_version } },
};
const feed = previousPath
  ? JSON.parse(readFileSync(previousPath, "utf8"))
  : { addons: { [gecko.id]: { updates: [] } } };
const { updates } = feed.addons[gecko.id];
const published = updates.find((update) => update.version === version);
if (published) {
  assert.deepEqual(published, entry, `Version ${version} already points to a different package.`);
} else {
  updates.push(entry);
  updates.sort((left, right) => right.version.localeCompare(left.version, "en", { numeric: true }));
}
process.stdout.write(`${JSON.stringify(feed, null, 2)}\n`);
