# Island feature: a terminal and feature icons that grow out of the notch.
# Needs no permission. Installs the dashboard too.
cask "lookout-island" do
  version "0.1.0"
  sha256 "REPLACE_WITH_SHA256_FROM_build/dist/SHA256SUMS"

  url "https://github.com/mfirmansyahidris/lookout/releases/download/v#{version}/lookout-island-#{version}.zip"
  name "Lookout Island"
  desc "Terminal and quick tools that open from the notch"
  homepage "https://github.com/mfirmansyahidris/lookout"

  depends_on macos: ">= :sonoma"
  depends_on arch: :arm64
  depends_on cask: "mfirmansyahidris/lookout/lookout"

  app "Lookout Island.app"

  uninstall quit: "io.github.mfirmansyahidris.lookout.island"

  zap trash: "~/Library/Preferences/io.github.mfirmansyahidris.lookout.island.plist"
end
