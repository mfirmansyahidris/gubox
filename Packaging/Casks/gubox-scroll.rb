# Scroll feature: a scroll direction for mice and another for trackpads.
# Needs Accessibility access, granted to this app only. Installs the dashboard too.
cask "gubox-scroll" do
  version "0.1.0"
  sha256 "REPLACE_WITH_SHA256_FROM_build/dist/SHA256SUMS"

  url "https://github.com/mfirmansyahidris/lookout/releases/download/v#{version}/gubox-scroll-#{version}.zip"
  name "guBOX Scroll"
  desc "Separate scroll directions for mice and trackpads"
  homepage "https://github.com/mfirmansyahidris/lookout"

  depends_on macos: ">= :sonoma"
  depends_on arch: :arm64
  depends_on cask: "mfirmansyahidris/gubox/gubox"

  app "guBOX Scroll.app"

  uninstall quit: "io.github.mfirmansyahidris.gubox.scroll"

  zap trash: "~/Library/Preferences/io.github.mfirmansyahidris.gubox.scroll.plist"
end
