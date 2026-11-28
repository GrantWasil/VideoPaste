cask "videopaste" do
  version "0.2.1"
  sha256 :no_check # Replace with the release DMG SHA-256 when publishing to a Homebrew tap.

  url "https://github.com/GrantWasil/VideoPaste/releases/download/v#{version}/VideoPaste-#{version}.dmg"
  name "VideoPaste"
  desc "Copy videos from Reddit and X to your macOS clipboard"
  homepage "https://github.com/GrantWasil/VideoPaste"

  depends_on macos: ">= :ventura"
  depends_on formula: "yt-dlp"
  depends_on formula: "ffmpeg"

  app "VideoPaste.app"

  zap trash: [
    "~/Library/Application Support/Arc/User Data/NativeMessagingHosts/com.grantwasil.videopaste.json",
    "~/Library/Application Support/BraveSoftware/Brave-Browser/NativeMessagingHosts/com.grantwasil.videopaste.json",
    "~/Library/Application Support/Chromium/NativeMessagingHosts/com.grantwasil.videopaste.json",
    "~/Library/Application Support/Google/Chrome Beta/NativeMessagingHosts/com.grantwasil.videopaste.json",
    "~/Library/Application Support/Google/Chrome Canary/NativeMessagingHosts/com.grantwasil.videopaste.json",
    "~/Library/Application Support/Google/Chrome Dev/NativeMessagingHosts/com.grantwasil.videopaste.json",
    "~/Library/Application Support/Google/Chrome for Testing/NativeMessagingHosts/com.grantwasil.videopaste.json",
    "~/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.grantwasil.videopaste.json",
    "~/Library/Application Support/Google/ChromeForTesting/NativeMessagingHosts/com.grantwasil.videopaste.json",
    "~/Library/Application Support/Microsoft Edge/NativeMessagingHosts/com.grantwasil.videopaste.json",
    "~/Library/Application Support/Mozilla/NativeMessagingHosts/com.grantwasil.videopaste.json",
    "~/Library/Application Support/VideoPaste",
    "~/Library/Application Support/Vivaldi/NativeMessagingHosts/com.grantwasil.videopaste.json",
    "~/Library/Preferences/com.grantwasil.videopaste.plist",
  ]

  caveats <<~EOS
    Open VideoPaste and go to Settings to click "Register Browser Extensions"
    so Firefox, Zen, Chrome, Brave, Arc, Edge, Vivaldi, or Chromium can talk
    to the local VideoPaste native helper.

    If you move VideoPaste.app to a different folder later, reopen Settings
    and click "Register Browser Extensions" to update the helper path.
  EOS
end
