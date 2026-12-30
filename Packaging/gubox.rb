# Scripts/bundle-app.sh fills in the version and the SHA-256 of the DMG and writes the
# result to build/dist/gubox.rb, ready for the Homebrew tap.
cask "gubox" do
  version "VERSION_HERE"
  sha256 "SHA256_HERE"

  url "https://github.com/mfirmansyahidris/gubox/releases/download/v#{version}/gubox-#{version}.dmg"
  name "guBOX"
  desc "System information, menu bar indicators, scroll directions and notch tools"
  homepage "https://github.com/mfirmansyahidris/gubox"

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "guBOX.app"

  uninstall quit: [
    "io.github.mfirmansyahidris.gubox",
    "io.github.mfirmansyahidris.gubox.android",
    "io.github.mfirmansyahidris.gubox.bar",
    "io.github.mfirmansyahidris.gubox.notch",
    "io.github.mfirmansyahidris.gubox.scroll",
    "io.github.mfirmansyahidris.gubox.voice",
  ]

  # The three apps are from guBOX 0.1.0, which installed its features next to itself.
  zap delete: "/Library/Audio/Plug-Ins/HAL/guBOX Mic.driver",
      trash:  [
    "#{appdir}/guBOX Menu Bar.app",
    "#{appdir}/guBOX Notch.app",
    "#{appdir}/guBOX Scroll.app",
    "~/Library/Application Support/guBOX Notch",
    "~/Library/Application Support/guBOX Voice",
    "~/Library/Application Support/guBOX",
    "~/Library/Caches/io.github.mfirmansyahidris.gubox",
    "~/Library/HTTPStorages/io.github.mfirmansyahidris.gubox",
    "~/Library/Preferences/io.github.mfirmansyahidris.gubox.android.plist",
    "~/Library/Preferences/io.github.mfirmansyahidris.gubox.bar.plist",
    "~/Library/Preferences/io.github.mfirmansyahidris.gubox.notch.plist",
    "~/Library/Preferences/io.github.mfirmansyahidris.gubox.plist",
    "~/Library/Preferences/io.github.mfirmansyahidris.gubox.scroll.plist",
    "~/Library/Preferences/io.github.mfirmansyahidris.gubox.voice.plist",
    "~/Library/Saved Application State/io.github.mfirmansyahidris.gubox.savedState",
  ]
end
