"use strict";

const fs = require("node:fs");
const path = require("node:path");

const REPOSITORY_ROOT = path.resolve(__dirname, "..");
const FIREFOX_CSS_PATH = path.join(
  REPOSITORY_ROOT,
  "firefox-extension/content/videopaste.css"
);
const FIREFOX_JS_PATH = path.join(
  REPOSITORY_ROOT,
  "firefox-extension/content/videopaste.js"
);
const CHROME_CSS_PATH = path.join(
  REPOSITORY_ROOT,
  "chrome-extension/content/videopaste.css"
);
const CHROME_JS_PATH = path.join(
  REPOSITORY_ROOT,
  "chrome-extension/content/videopaste.js"
);

const SHADOW_STYLES_START =
  "  // BEGIN SYNCED SHADOW_BUTTON_STYLES (from content/videopaste.css; run `node scripts/sync-extension-shared.cjs`)";
const SHADOW_STYLES_END = "  // END SYNCED SHADOW_BUTTON_STYLES";

function escapeTemplateLiteral(text) {
  return text
    .replaceAll("\\", "\\\\")
    .replaceAll("`", "\\`")
    .replaceAll("${", "\\${");
}

function formatShadowButtonStylesBlock(cssText) {
  const normalized = cssText.replace(/\r\n/g, "\n").trimEnd();
  const indented = normalized
    .split("\n")
    .map((line) => (line.length > 0 ? `    ${escapeTemplateLiteral(line)}` : ""))
    .join("\n");

  return [
    SHADOW_STYLES_START,
    "  const SHADOW_BUTTON_STYLES = `",
    indented,
    "  `;",
    SHADOW_STYLES_END,
  ].join("\n");
}

function replaceShadowStylesBlock(jsText, cssText) {
  const startIndex = jsText.indexOf(SHADOW_STYLES_START);
  const endIndex = jsText.indexOf(SHADOW_STYLES_END);
  if (startIndex === -1 || endIndex === -1 || endIndex <= startIndex) {
    throw new Error(
      "Missing or malformed SHADOW_BUTTON_STYLES sync markers in firefox-extension/content/videopaste.js"
    );
  }

  const before = jsText.slice(0, startIndex);
  const after = jsText.slice(endIndex + SHADOW_STYLES_END.length);
  return `${before}${formatShadowButtonStylesBlock(cssText)}${after}`;
}

function syncSharedFiles({ check = false } = {}) {
  const firefoxCssBuffer = fs.readFileSync(FIREFOX_CSS_PATH);
  const firefoxCssText = firefoxCssBuffer.toString("utf8");
  const firefoxJsText = fs.readFileSync(FIREFOX_JS_PATH, "utf8");
  const expectedFirefoxJsText = replaceShadowStylesBlock(
    firefoxJsText,
    firefoxCssText
  );
  const expectedFirefoxJsBuffer = Buffer.from(expectedFirefoxJsText, "utf8");

  const changes = [];

  if (firefoxJsText !== expectedFirefoxJsText) {
    if (check) {
      changes.push(
        "firefox-extension/content/videopaste.js (SHADOW_BUTTON_STYLES out of sync with firefox-extension/content/videopaste.css)"
      );
    } else {
      fs.writeFileSync(FIREFOX_JS_PATH, expectedFirefoxJsText, "utf8");
      changes.push("firefox-extension/content/videopaste.js");
    }
  }

  const chromeCssBuffer = fs.existsSync(CHROME_CSS_PATH)
    ? fs.readFileSync(CHROME_CSS_PATH)
    : null;
  if (!chromeCssBuffer || !chromeCssBuffer.equals(firefoxCssBuffer)) {
    if (check) {
      changes.push(
        "chrome-extension/content/videopaste.css (drifted from firefox-extension/content/videopaste.css)"
      );
    } else {
      fs.writeFileSync(CHROME_CSS_PATH, firefoxCssBuffer);
      changes.push("chrome-extension/content/videopaste.css");
    }
  }

  const chromeJsBuffer = fs.existsSync(CHROME_JS_PATH)
    ? fs.readFileSync(CHROME_JS_PATH)
    : null;
  if (!chromeJsBuffer || !chromeJsBuffer.equals(expectedFirefoxJsBuffer)) {
    if (check) {
      changes.push(
        "chrome-extension/content/videopaste.js (drifted from firefox-extension/content/videopaste.js)"
      );
    } else {
      fs.writeFileSync(CHROME_JS_PATH, expectedFirefoxJsBuffer);
      changes.push("chrome-extension/content/videopaste.js");
    }
  }

  return changes;
}

function checkSharedFiles() {
  return syncSharedFiles({ check: true });
}

if (require.main === module) {
  const args = process.argv.slice(2);
  let check = false;

  for (const arg of args) {
    if (arg === "--check") {
      check = true;
    } else {
      console.error(`Unknown argument: ${arg}`);
      process.exit(1);
    }
  }

  try {
    const changes = syncSharedFiles({ check });
    if (check) {
      if (changes.length > 0) {
        console.error(
          "Extension shared files are out of sync. Run `node scripts/sync-extension-shared.cjs`:\n" +
            changes.map((entry) => `  - ${entry}`).join("\n")
        );
        process.exit(1);
      }
      console.log("Extension shared files are synchronized.");
    } else if (changes.length > 0) {
      console.log(
        "Synchronized extension shared files:\n" +
          changes.map((entry) => `  - ${entry}`).join("\n")
      );
    } else {
      console.log("Extension shared files are already synchronized.");
    }
  } catch (error) {
    console.error(error.message);
    process.exit(1);
  }
}

module.exports = {
  SHADOW_STYLES_END,
  SHADOW_STYLES_START,
  checkSharedFiles,
  formatShadowButtonStylesBlock,
  replaceShadowStylesBlock,
  syncSharedFiles,
};
