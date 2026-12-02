cask "launchdot" do
  version "@VERSION@"
  sha256 "@SHA256@"

  url "https://github.com/Samuelbrandani/launchdot/releases/download/v#{version}/Launchdot-#{version}.dmg"
  name "Launchdot"
  desc "Run your app without opening an IDE: a dot on the screen edge that runs, reloads and manages emulators"
  homepage "https://github.com/Samuelbrandani/launchdot"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: ">= :sonoma"

  app "Launchdot.app"

  uninstall quit: "com.samuelbrandani.launchdot"

  zap trash: [
    "~/.local/bin/launchdot",
    "~/Library/Application Support/Launchdot",
    "~/Library/Caches/com.samuelbrandani.launchdot",
    "~/Library/HTTPStorages/com.samuelbrandani.launchdot",
    "~/Library/Logs/Launchdot",
    "~/Library/Preferences/com.samuelbrandani.launchdot.plist",
    "~/Library/Saved Application State/com.samuelbrandani.launchdot.savedState",
  ]
end
