# Menu bar feature: system indicators and collapsing other apps' icons.
# Installs the dashboard too, where its settings live.
cask "gubox-menubar" do
  version "0.1.0"
  sha256 "REPLACE_WITH_SHA256_FROM_build/dist/SHA256SUMS"

  url "https://github.com/mfirmansyahidris/lookout/releases/download/v#{version}/gubox-menubar-#{version}.zip"
  name "guBOX Menu Bar"
  desc "System indicators in the menu bar, and collapsing other apps' icons"
  homepage "https://github.com/mfirmansyahidris/lookout"

  depends_on macos: ">= :sonoma"
  depends_on arch: :arm64
  depends_on cask: "mfirmansyahidris/gubox/gubox"

  app "guBOX Menu Bar.app"

  uninstall quit: "io.github.mfirmansyahidris.gubox.bar"

  zap trash: "~/Library/Preferences/io.github.mfirmansyahidris.gubox.bar.plist"
end
