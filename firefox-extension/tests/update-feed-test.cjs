"use strict";

const assert = require("node:assert/strict");
const { execFileSync } = require("node:child_process");
const { createHash } = require("node:crypto");
const fs = require("node:fs");
const { tmpdir } = require("node:os");
const path = require("node:path");
const manifest = require("../manifest.json");

const scratch = fs.mkdtempSync(path.join(tmpdir(), "videopaste-update-feed-"));
const remote = path.join(scratch, "remote.git");
const ref = "refs/heads/firefox-updates";
const id = manifest.browser_specific_settings.gecko.id;
const scripts = path.resolve(__dirname, "../../scripts");

function run(command, args, cwd = scratch) {
  return execFileSync(command, args, {
    cwd,
    encoding: "utf8",
    stdio: ["ignore", "pipe", "pipe"],
  });
}

function fixture(version) {
  const root = path.join(scratch, version);
  fs.mkdirSync(path.join(root, "scripts"), { recursive: true });
  fs.mkdirSync(path.join(root, "firefox-extension"));
  for (const name of ["publish-firefox-update.sh", "firefox-update-manifest.cjs"]) {
    fs.copyFileSync(path.join(scripts, name), path.join(root, "scripts", name));
  }
  const source = JSON.stringify({ ...manifest, version });
  fs.writeFileSync(path.join(root, "firefox-extension", "manifest.json"), source);
  fs.writeFileSync(path.join(root, "manifest.json"), source);
  const name = `videopaste-firefox-${version}.xpi`;
  const releasePath = path.join(root, name);
  const publish = () => run("bash", ["scripts/publish-firefox-update.sh", name, remote], root);
  return { root, name, releasePath, publish };
}

function feed() {
  return JSON.parse(run("git", ["--git-dir", remote, "show", `${ref}:updates.json`]));
}

try {
  run("git", ["init", "--bare", remote]);
  const first = fixture("0.2.9");
  run("zip", ["-q", first.name, "manifest.json"], first.root);
  assert.throws(first.publish, /Expected a Mozilla-signed XPI/);
  assert.equal(run("git", ["--git-dir", remote, "for-each-ref", ref]), "");

  const second = fixture("0.2.10");
  for (const release of [second, first]) {
    // Placeholder for the archive entry added by Mozilla in production.
    fs.mkdirSync(path.join(release.root, "META-INF"));
    fs.writeFileSync(path.join(release.root, "META-INF", "mozilla.rsa"), "fixture");
    run("zip", ["-q", release.name, "manifest.json", "META-INF/mozilla.rsa"], release.root);
    release.publish();
  }

  const updates = feed().addons[id].updates;
  assert.deepEqual(updates.map((entry) => entry.version), ["0.2.10", "0.2.9"]);
  assert.deepEqual(updates[0], {
    version: "0.2.10",
    update_link: `${manifest.homepage_url}/releases/download/v0.2.10/${second.name}`,
    update_hash: `sha256:${createHash("sha256").update(fs.readFileSync(second.releasePath)).digest("hex")}`,
    applications: { gecko: { strict_min_version: manifest.browser_specific_settings.gecko.strict_min_version } },
  });
  const tip = run("git", ["--git-dir", remote, "rev-parse", ref]);
  first.publish();
  assert.equal(run("git", ["--git-dir", remote, "rev-parse", ref]), tip);
  fs.appendFileSync(second.releasePath, "different bytes");
  assert.throws(second.publish, /already points to a different package/);
  assert.equal(run("git", ["--git-dir", remote, "rev-parse", ref]), tip);
  console.log("Firefox update feed test passed.");
} finally {
  fs.rmSync(scratch, { recursive: true, force: true });
}
