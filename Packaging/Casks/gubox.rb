# Dashboard: Home, System and Settings, plus the settings page of every installed
# feature. Features are separate casks that depend on this one.
cask "gubox" do
  version "0.1.0"
  sha256 "REPLACE_WITH_SHA256_FROM_build/dist/SHA256SUMS"

  url "https://github.com/mfirmansyahidris/lookout/releases/download/v#{version}/gubox-#{version}.zip"
  name "guBOX"
  desc "Dashboard and settings for the guBOX macOS utilities"
  homepage "https://github.com/mfirmansyahidris/lookout"

  depends_on macos: ">= :sonoma"
  depends_on arch: :arm64

  app "guBOX.app"

  uninstall quit: "io.github.mfirmansyahidris.gubox"

  zap trash: [
    "~/Library/Preferences/io.github.mfirmansyahidris.gubox.plist",
    "~/Library/Saved Application State/io.github.mfirmansyahidris.gubox.savedState",
  ]
end
