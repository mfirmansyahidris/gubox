# Island feature: a terminal and feature icons that grow out of the notch.
# Needs no permission. Installs the dashboard too.
cask "gubox-notch" do
  version "0.1.0"
  sha256 "REPLACE_WITH_SHA256_FROM_build/dist/SHA256SUMS"

  url "https://github.com/mfirmansyahidris/lookout/releases/download/v#{version}/gubox-notch-#{version}.zip"
  name "guBOX Notch"
  desc "Terminal and quick tools that open from the notch"
  homepage "https://github.com/mfirmansyahidris/lookout"

  depends_on macos: ">= :sonoma"
  depends_on arch: :arm64
  depends_on cask: "mfirmansyahidris/gubox/gubox"

  app "guBOX Notch.app"

  uninstall quit: "io.github.mfirmansyahidris.gubox.notch"

  zap trash: "~/Library/Preferences/io.github.mfirmansyahidris.gubox.notch.plist"
end
