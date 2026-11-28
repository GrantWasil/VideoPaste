import { readFile } from "node:fs/promises";
import { JwtApiAuth } from "../firefox-extension/node_modules/web-ext/lib/util/submit-addon.js";

const manifest = JSON.parse(await readFile("firefox-extension/manifest.json", "utf8"));
const id = encodeURIComponent(manifest.browser_specific_settings.gecko.id);
const policy = await readFile("PRIVACY.md", "utf8");
const auth = new JwtApiAuth({
  apiKey: process.env.WEB_EXT_API_KEY,
  apiSecret: process.env.WEB_EXT_API_SECRET,
});
const response = await fetch(`https://addons.mozilla.org/api/v5/addons/addon/${id}/eula_policy/`, {
  method: "PATCH",
  headers: {
    Authorization: await auth.getAuthHeader(),
    "Content-Type": "application/json",
  },
  body: JSON.stringify({ privacy_policy: { "en-US": policy } }),
});
if (!response.ok) {
  throw new Error(`Mozilla privacy policy update failed (HTTP ${response.status}): ${await response.text()}`);
}
console.log("Mozilla Add-ons privacy policy updated.");
