# Scroll feature: a scroll direction for mice and another for trackpads.
# Needs Accessibility access, granted to this app only. Installs the dashboard too.
cask "lookout-scroll" do
  version "0.1.0"
  sha256 "REPLACE_WITH_SHA256_FROM_build/dist/SHA256SUMS"

  url "https://github.com/mfirmansyahidris/lookout/releases/download/v#{version}/lookout-scroll-#{version}.zip"
  name "Lookout Scroll"
  desc "Separate scroll directions for mice and trackpads"
  homepage "https://github.com/mfirmansyahidris/lookout"

  depends_on macos: ">= :sonoma"
  depends_on arch: :arm64
  depends_on cask: "mfirmansyahidris/lookout/lookout"

  app "Lookout Scroll.app"

  uninstall quit: "io.github.mfirmansyahidris.lookout.scroll"

  zap trash: "~/Library/Preferences/io.github.mfirmansyahidris.lookout.scroll.plist"
end
