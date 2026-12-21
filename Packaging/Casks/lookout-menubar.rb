# Menu bar feature: system indicators and collapsing other apps' icons.
# Installs the dashboard too, where its settings live.
cask "lookout-menubar" do
  version "0.1.0"
  sha256 "REPLACE_WITH_SHA256_FROM_build/dist/SHA256SUMS"

  url "https://github.com/mfirmansyahidris/lookout/releases/download/v#{version}/lookout-menubar-#{version}.zip"
  name "Lookout Menu Bar"
  desc "System indicators in the menu bar, and collapsing other apps' icons"
  homepage "https://github.com/mfirmansyahidris/lookout"

  depends_on macos: ">= :sonoma"
  depends_on arch: :arm64
  depends_on cask: "mfirmansyahidris/lookout/lookout"

  app "Lookout Menu Bar.app"

  uninstall quit: "io.github.mfirmansyahidris.lookout.bar"

  zap trash: "~/Library/Preferences/io.github.mfirmansyahidris.lookout.bar.plist"
end
