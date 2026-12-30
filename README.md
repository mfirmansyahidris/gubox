<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Support/Logo/gubox-logo-dark.svg">
  <img src="Support/Logo/gubox-logo-light.svg" alt="guBOX" width="380">
</picture>

# guBOX

**General Utility Box.** A lightweight, native macOS app for quick system information and controls.

guBOX is built with Swift, SwiftUI and AppKit. System data comes straight from Mach,
`sysctl` and IOKit. Its one third-party dependency is
[SwiftTerm](https://github.com/migueldeicaza/SwiftTerm), for the terminal in the notch.

## Install

guBOX needs macOS 14 Sonoma or later and Apple silicon. Install it in one of two ways:

- **Homebrew**

  ```bash
  brew install --cask mfirmansyahidris/tap/gubox
  ```

  Homebrew asks whether to trust the cask, because it is not one of its own: press `y`. If it
  says the tap is untrusted instead, run this and install again:

  ```bash
  brew trust --cask mfirmansyahidris/tap/gubox
  ```

- **DMG**: download `gubox-<version>.dmg` from the
  [latest release](https://github.com/mfirmansyahidris/gubox/releases/latest), open it and
  drag guBOX to Applications.

guBOX is not notarized by Apple, so macOS blocks it the first time, whichever way you
installed it. [Allow it once](#if-macos-blocks-gubox) and it opens normally from then on.

The first time it opens, guBOX asks which features to add. The ones you leave out, and new
ones that come with an update, stay in the sidebar under "Not installed", each with an Add button. To
remove one again, right-click it in the sidebar; its settings are kept.

### If macOS blocks guBOX

Apple only notarizes apps from paid developer accounts, and guBOX doesn't have one. macOS
therefore says that it could not check guBOX for malicious software. To allow it:

1. Open guBOX from Applications. When the message appears, click **Done**, not **Move to Trash**.
2. Open System Settings → **Privacy & Security** and scroll down to **Security**.
3. Next to the message about guBOX, click **Open Anyway**. The button stays for about an
   hour; if it is gone, open guBOX again.
4. Confirm that you want to open it, with your password if macOS asks.

The features you add in guBOX open without asking again. These are the steps
[Apple gives](https://support.apple.com/102445) for apps it has not checked.

Or do it in Terminal. This removes the mark macOS puts on downloaded apps:

```bash
chmod -R u+w /Applications/guBOX.app && xattr -dr com.apple.quarantine /Applications/guBOX.app
```

Either way, only do this for a copy that came from this repository's
[releases](https://github.com/mfirmansyahidris/gubox/releases) or the Homebrew command above.

To remove guBOX, open its Settings and click **Uninstall**, or move it to the Trash: its features
are inside it and go along. Uninstall can delete the settings too. If you installed it with Homebrew, run
`brew uninstall --force --cask gubox` afterwards to clear its record.

With Homebrew alone: `brew uninstall --cask gubox`, with `--zap` to delete the settings too.

## Features

| Feature  | Status      | What it does                                                         |
| -------- | ----------- | -------------------------------------------------------------------- |
| Overview | Available   | Live CPU, memory, network and disk, with hardware info, SSD health, data written per day, the battery's health and last 24 hours, temperatures and the fan, and the apps that use the most CPU, memory, network, disk and battery |
| Menu bar | Available   | Indicators: live stats in the menu bar and a mini dashboard panel. Collapse: hide other apps' icons behind an arrow. |
| Scroll   | Available   | A scroll direction for mice and another for trackpads, applied together. Needs Accessibility access for guBOX Scroll only |
| Notch    | Available   | Quick tools that grow out of the notch: tabs for a terminal, note, file shelf, snippets and Features (keep awake, timer, stopwatch, screen recorder) |
| Voice    | Available   | guBOX Mic, a microphone for calls that passes only your voice and leaves out other people. Needs Microphone access for guBOX Voice only |
| Android  | Available   | Shows an Android phone in Finder when you plug it in with a USB cable and choose File transfer on it, to copy files both ways, with nothing to install on the phone. With the app guBOX Connect on the phone, paired once with a QR code, any app there can share files to Downloads on the Mac, and text to its clipboard. Share screen in the app shows the phone's screen in a window on the Mac, only to look at. Files and text dropped on the Android page wait on the Mac until the app is opened, then go to the phone's Downloads or its clipboard |
| Network  | Available   | Network Analyzer, a running log with filters. Apps opens one app and shows each of its requests, with no network change. Log shows the new HTTPS connections of every app; it adds firewall rules after your password and removes them when you stop. With lists that guBOX downloads once a day while you use Network ([HaGeZi TIF Mini](https://github.com/hagezi/dns-blocklists), GPL-3.0, and [Feodo Tracker](https://feodotracker.abuse.ch)), connections to servers reported for malware, phishing, scams or spam are marked and shown on the notch; the check is made on your Mac and blocks nothing |
| Cleaner  | Available   | Clean up, uninstall, startup items, large files, duplicates, a disk map and a review of the Trash |
| MCP      | Available   | Lets Claude Code, and other agents that support MCP, show alerts and questions in the notch, put files on the File shelf, keep the Mac awake, and read the Mac's figures and disk use. Off until you add it and switch it on |

Each metric card can switch between display styles: number, number and ring,
graph, and bars (with a per-core grid for CPU). The choice is remembered.

Metrics show together in one menu bar item (the default, with a gap you set) or as
separate items. Grouped, one click shows every metric in the mini dashboard; separate,
each item can sit anywhere in the menu bar and opens a panel for its own metric. In
Menu bar → Indicators, with a live preview:

- add items from a catalog: CPU, memory, network, disk activity (read/write speed),
  disk space, and chip, SSD and battery temperature
- drag to reorder; separate items can also be ⌘-dragged in the menu bar, and both stay in sync
- per item: label, number, visualization (none, ring, graph, bars or pie, as the
  metric allows), size, text size, what appears on hover (nothing, a tooltip or a detail card),
  number and visualization colors, left and right margins, space between icon and number
- network and disk activity rings are split: the right half is download or read, the
  left half upload or write. Network fills at 2 MB/s at first, then at the fastest speed
  seen on the current network (never above its link speed) and starts over when the
  network changes; disk fills at the fastest speed of the last minute, at least 5 MB/s.
  No permissions needed
- the memory ring also shows swap from the same start; a full turn of swap is a limit you
  type in GB (2 GB by default, about right for 16 GB of memory). Where memory and swap
  overlap the ring is coral, swap past memory is yellow. Above the limit swap turns red
  and "!" appears in the middle
- temperatures show in °C or °F (Settings); readings and thresholds are stored in °C
- temperature rings and graphs can take their color from the reading: green while cool,
  yellow at 80% of the threshold, the warning color at the threshold (on by default)
- the memory graph and bar use the same colors from the bottom, with "!" beside them above
  the limit; the memory pie keeps its wedges and gets a thin swap line around it
- a threshold (percentage, speed or °C); above it the visualization switches to a
  warning color

Menu bar → Collapse → "Collapse menu bar icons" adds an arrow and a divider. Icons ⌘-dragged
left of the divider hide until the arrow is clicked, and hide again after a delay you
choose. It works like a divider that grows wide enough to push those icons off screen,
so it needs no permissions. macOS shows and hides the icons at once; only the arrow
animates.

Temperatures come from the IOHIDEventSystem sensors and are read every 3 seconds,
only while a temperature item is shown. Each feature that runs on its own has its own
"Start at login" switch at the top of its page. The Menu bar page is one page in three
columns under a live preview: the items, the selected item's options, and a settings
panel on the right with start at login, collapse (the ⓘ button explains how to choose
what hides), show items together or separately, and the space between items.

Clicking any item opens a mini dashboard.

### Scroll

guBOX Scroll gives mice and trackpads each their own direction, Natural or
Standard, at the same time. Trackpads and the Magic Mouse send continuous scroll
events and count as trackpads; mouse wheels count as mice. It reads every scroll
event through an event tap, which needs Accessibility access. macOS grants that to
guBOX Scroll alone, never to the dashboard or the menu bar. The Scroll page shows
whether access is granted, asks macOS for it, and opens the right System Settings
pane. Run it from `/Applications` (`make install`): macOS does not keep the
permission for apps run from `build/`, and an ad-hoc signed build needs access
again after every rebuild.

### Cleaner

Cleaner is part of the dashboard, so nothing of it runs while guBOX is closed. It scans only
when asked. What it removes goes to the Trash together, with **Restore** to put it back and
**Delete permanently** once it is there. Files of open apps and of macOS are left alone.

- **Clean up**: leftovers of apps that are gone, logs, app caches, developer files, old
  installers and iPhone backups. Nothing is ticked at first: you see each file and choose it
- **Uninstall**: an app with everything it saved, or without the files you untick.
  Finder moves the apps, so macOS asks once whether guBOX may control it
- **Startup**: what opens at login or runs in the background, with a switch for each
- **Large files** and **Duplicates**: your own files, by size and last use, or exactly the same
- **Disk map**: which folders use the most space
- **Trash review**: everything in the Trash with a reason. Exact copies, installers of installed
  apps and the like are suggested; a file with no other copy never is. Needs Full Disk Access,
  which also lets Clean up see more

### Notch

guBOX Notch grows out of the notch. It opens when the pointer rests on the notch (or,
as a setting, on a click on it) and with ⌃`, and closes when you click elsewhere. With
the click trigger, the edge of the notch lights while the pointer is on it. Only that
trigger makes the notch take clicks; otherwise clicks reach the menu bar.

Tabs show as icons beside the camera, packed against the panel's left and right
edges; the chosen tab fills the panel below the notch, and ⌘1 to ⌘9 switch tabs.
The terminal tab is the terminal alone.

- **Tabs**: terminal (your login shell, kept running while closed; [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm), MIT),
  quick note, file shelf, snippets and Features are on by default. Clipboard history is off by default, as are the tabs that need a
  permission, which they ask for only when you press their button: Today (Calendar),
  Reminders (add one with a time, and tick off what is done), Now playing (control of Music or Spotify) and Screenshots.
- **Features**: round buttons spread across the panel: keep awake (15 min to
  indefinitely, and with the lid closed too, on battery as well, with only the display off: that asks for
  an administrator's password), a timer, a stopwatch, a lock for the
  built-in keyboard (30 s to 5 min, to clean it or to put another keyboard on it; other
  keyboards keep working; from macOS 15, with the Input Monitoring permission), and a button that opens Clock. A button's
  controls open in a circle that grows out of it. A running timer or stopwatch shows
  beside the notch while the panel is closed, a locked keyboard does too (a click there
  unlocks it), and keep awake's icon blinks there in its
  last minute (adjustable), with an alert when it ends. Clock's own alarms and timers can't be
  read by other apps.
- **Record screen**: records the entire screen, a window or an area you drag, as a smaller
  file or in the best quality (HEVC). Mac audio and Microphone are off until you turn them
  on, one or both; with a window, Mac audio is only what its app plays. The time shows
  beside the notch, a click there stops it, and the file goes to the file shelf. Needs
  Screen Recording, and Microphone for your voice.
- **Present**: draw on the screen (pen, highlighter, arrow, box), highlight the pointer,
  dim all but a spotlight, or zoom in. The tools sit beside the camera; click the chosen
  one again to work in the app below. Esc clears the ink, then turns the
  effects off, then closes the tools. Only zoom needs a
  permission, Screen Recording, and asks the first time.
- **Alerts from other apps**: apps and scripts can show an alert on the notch with a link.
  Off until you turn it on in Notch → Alerts, as any app can use it. It shows text only, at
  most 10 alerts a minute:

  ```bash
  open -g "gubox://alert?title=Build%20finished&text=3%20min&app=com.apple.Terminal&level=good"
  ```

  Only `title` is needed. `text` shows on the card, not on the pill. `icon` is the name of an
  SF Symbol; without it the alert has the icon of `app` (a bundle ID), or of the app that
  opened the link. Scripts need `app` for that. `level` is `good`, `warning` or `critical`.
  `button` adds a button that opens the web page in `open`, or else the app; the alert then
  stays until you pick a button.
- **Which tab opens**: the one where something new happened (a file dropped on the
  notch, a note, a snippet, a timer that ran out) until you pick another; otherwise
  the terminal or Features, whichever you picked last.
- **File shelf**: drop files on the notch or the shelf to keep them for a moment and
  drag them out later. Pinned items stay: they open with a click and can't be dragged
  out. Apps and folders dropped there are pinned where they are; other files are kept,
  copied or moved into the shelf, as set. Right-click to pin or unpin. Draw a box
  around several, or ⌘- or ⇧-click them, to drag them out together.

At the top of the Notch page the notch can be dragged along the top of the screen; what
grows out of it follows and stays clear of the camera. The notch shows while it is
dragged; after that its new place is invisible until something opens there.

The Notch page has three tabs:

- **Appearance**: the closed shape (width, height and bottom radius, matched to this
  Mac's notch by default), the panel's colour, the open and close animation (grow
  from the notch, or zoom out of the notch's shape or a small half circle; closing
  plays it in reverse), curved top corners, and the light
  along the edge (spread from the camera, run around the notch, bottom edge or
  shimmer; white, rainbow or a colour of your own; thickness).
- **Content**: which Features buttons and tabs show, their order, the side of the
  camera for each tab icon, and the terminal's font size and scrollback.
- **Behaviour**: start at login, the panel on or off (off: the notch does nothing),
  the trigger, the light hint and its delay, closing when focus moves, and ⌃`.

"Try the animation" on the page opens and closes the notch in the preview, with the
current settings and the real one's shapes, light and timing. Only the clipping shape and the light animate; the content keeps its size, so
opening costs a brief 1–9% of one core. Measured on an M-series Mac: about 10 MB
before the first opening, about 28 MB with the terminal open.

### Voice

guBOX Voice adds a microphone to the Mac, **guBOX Mic**. Choose it in a call app, and the
app hears you but not the people around you. The Voice page sets it up in three steps:
Microphone access, installing guBOX Mic (an audio driver in `/Library/Audio/Plug-Ins/HAL`,
so macOS asks for an administrator's password and sound stops for a moment), and about 30
seconds of your voice. Removing the feature in the sidebar removes the driver too;
**Uninstall Voice** on the page also takes back Microphone access and removes your saved
voice and the settings.

- Everything runs on this Mac. A voice is kept as 256 numbers in
  `~/Library/Application Support/guBOX Voice`, readable by you only; the recording is not kept.
- The real microphone is on only while an app uses guBOX Mic, or while you test or record on
  the page.
- The page shows live how a voice is recognised: the spectrum of the sound, the voice in it
  next to the saved one, and how well they match. It is worked out only while the page is open.
- **Test** records up to 15 seconds and plays back what other apps would hear. Change
  **Matching** or a switch and play it again to compare on the same sound. It is kept in memory only,
  until you leave the page.
- What passes comes out about 0.8 seconds late: a voice can't be told from less. With **Only
  my voice** off, everyone passes without that delay.
- Your voice is recorded in four tones (normal, a little higher, high, a little lower), as one
  that goes up or down a lot sounds like someone else's to the model. The page measures the
  tone and only counts the one it asks for. Matching any of the four lets you through.
- **Reduce noise** takes out fans, keyboards and the like, with the Sound Isolation that is
  part of macOS; **Strength** sets how much of them goes. It is a switch of its own: with **Only my voice** off, it adds 0.1 seconds.
- It opens and closes, and does not take voices apart: someone who talks at the same time as
  you is heard too. Voices much like yours can slip through; **Matching** sets how strict it is.

The models are [WeSpeaker ResNet34](https://huggingface.co/FluidInference/speaker-diarization-coreml)
(CC BY 4.0), cut down by `Scripts/shrink-voice-model.py` to one voice and 1.6 seconds at a
time, and [Silero VAD](https://huggingface.co/FluidInference/silero-vad-coreml) (MIT).

### MCP

The MCP page lets Claude and other agents use parts of guBOX. Switch it on, then add guBOX to
the agents you want: Claude Code (`claude mcp add --scope user`), Codex (`codex mcp add`, also
for Codex in the ChatGPT app) or Antigravity (an entry in `~/.gemini/config/mcp_config.json`).
Only the ones on your Mac are listed; for others, **Copy setup** copies what they need.
Sessions that are already open find guBOX after a restart. Switching MCP off takes guBOX out
of all of them.

- **In the notch**: a short alert, a question with up to three buttons that waits for your
  answer, files on the File shelf (never moved from where they are), and keep awake for up to
  4 hours, never with the lid closed. These need the Notch.
- **Read only**: the Mac's figures, what fills the disk, and, off until you switch it on, the
  connections that Network records (apps and servers, no pages).
- Each has its own switch. An agent does not see what is switched off.
- Agents can't move or delete files with guBOX, record the screen, or use Voice or the
  terminals in the notch.

What an agent reads this way goes to the company that runs it, as with anything else it reads.
The agent starts the server, `guBOX.app/Contents/MacOS/GuBoxMCP`, which runs as long as the
agent's session. It reaches the Notch through a socket in `~/Library/Application Support/guBOX`
that only you can open.

## Processes

guBOX is not one long-running app. Each feature that has to keep running is its
own small process, and the dashboard runs only while you use it:

| Process | Built with | Runs | Memory |
|---|---|---|---|
| `guBOX.app` (dashboard, settings) | SwiftUI | only while its window is open | ~90 MB while open, 0 when closed |
| `guBOX Menu Bar.app` (menu bar items, panel, hover cards) | AppKit only | always | ~11–13 MB |
| `guBOX Scroll.app` (scroll direction per device) | AppKit only | always | small; works only while you scroll |
| `guBOX Notch.app` (notch panel: buttons and tabs) | AppKit + SwiftTerm | always | ~10 MB, ~28 MB with the terminal open |
| `guBOX Voice.app` (microphone for your voice only) | AppKit + Core ML | always | small; listens only while guBOX Mic is in use, then ~3% of one core |
| `GuBoxMCP` (MCP server) | no UI | one for each agent session, while MCP is set up | ~4 MB |

The helpers are inside `guBOX.app`, so Applications shows one app. Opening guBOX starts the
helpers of the features you added. Closing the dashboard quits it
entirely; the menu bar item keeps running. Quit in the menu bar panel quits
everything. Settings are stored in the dashboard's defaults domain, and the
dashboard tells the helpers when they change (a distributed notification), so the
menu bar item updates immediately.

## Packaging

People install one app, `guBOX.app`. The features that keep running are small apps inside it,
in `Contents/Library/LoginItems`:

| App | Contains |
|---|---|
| `guBOX.app` | Dashboard: Overview (this Mac at a glance), Settings, and the settings page of each installed feature |
| `guBOX Menu Bar.app` | Menu bar indicators and collapsing other apps' icons |
| `guBOX Scroll.app` | Scroll direction per device (needs Accessibility for this app) |
| `guBOX Notch.app` | Notch panel with buttons and tabs (permissions only for the tabs that need them) |
| `guBOX Voice.app` | Microphone for your voice only, with its driver, guBOX Mic (needs Microphone for this app) |

Adding a feature turns it on (a setting) and starts its app, without a download or another
Open Anyway; the ones you haven't added are listed under "Not installed". Each time it opens,
the dashboard restarts features still running from before guBOX was replaced, by Homebrew for
example. guBOX 0.1.0 installed the features next to itself; a newer version moves those to the
Trash and keeps them added.

In the Trash, guBOX takes its features along: they leave Start at login and quit. If the
Notch is on, it first offers to put guBOX back or to delete its settings too.

Each feature app registers itself to start at login; its switch is at
the top of the feature's page.

To let the phone app reach the Mac from another network, make a Firebase Realtime Database with
the rules in `Android/meeting-rules.json` and put its address in `Support/meeting-url`, which Git
ignores. Without it, both must be on the same network.

`Scripts/bundle-app.sh` writes the DMG and its Homebrew cask, `gubox.rb`, to `build/dist/`.
The cask comes from `Packaging/gubox.rb` and lives in a tap of its own, the public GitHub
repository `homebrew-tap`, as `Casks/gubox.rb`.

Light and dark appearance are supported, following the system or set in Settings.

## Coming from Lookout

guBOX was called Lookout. Each app copies Lookout's settings and files the first time it
starts and leaves the old ones in place. macOS treats guBOX as a new app, so it asks for
Accessibility and Screen Recording again. Quit and remove the Lookout apps, or both run.

## Updates

The dashboard looks for a new release on GitHub each time it opens; nothing checks in the
background. When there is one, a card at the bottom of the sidebar offers it. Update
downloads the new guBOX with its features, verifies it, quits the helpers, swaps the app and
opens the dashboard again. If it can't be replaced, the version it had stays. Settings → Updates has the version and
"Check now".

The dashboard only accepts a release whose `update.json` is signed with the release key
(Ed25519); that file holds the SHA-256 of the zip. Builds without
`Support/update-key.pub` never update themselves.

### Publishing a release

Once, make the release key and keep a backup of it. Without it, installed copies can't be
updated anymore:

```bash
mkdir -p ~/.gubox
swift Scripts/release-key.swift create ~/.gubox/release.key > Support/update-key.pub
```

Then, for each release, write what's new in a text file (one line per change) and run:

```bash
SIGN_IDENTITY="certificate name" Scripts/release.sh 0.2.0 notes.txt
```

Publish everything in `build/release/` as assets of a GitHub release tagged `v0.2.0`, then
replace `Casks/gubox.rb` in the tap with `build/dist/gubox.rb`.

Sign every release with the same certificate: macOS ties Accessibility and Screen
Recording access to it. With the default ad-hoc signature, every update loses them.

## Requirements

- macOS 14 Sonoma or later, Apple silicon
- Xcode 16 or later (Swift 6)

## Build and run

```bash
make run      # build guBOX into build/ and open it
make install  # build, copy guBOX to /Applications and open it there
make test     # run unit tests
make build    # debug build only
```

You can also open `Package.swift` in Xcode and run the `GuBox` scheme.

## Project structure

```
Sources/
  GuBoxCore/              Platform layer, no UI
    Models/               CPUUsage, MemoryUsage, NetworkThroughput, DiskUsage, SystemInfo
    Readers/              Mach, sysctl and IOKit readers
    Calculations/         Pure math (CPU load, rates), unit tested
    Support/              History buffer, sysctl helpers
  GuBoxKit/               Shared by every process, AppKit only (never SwiftUI)
    Settings/             AppSettings, synced between processes
    Monitoring/           SystemMonitor, the shared sampler
    Processes/            Process identities and inter-process messages
    Removal/              Watches for the dashboard going to the Trash, and uninstalls
    StatusItem/           Menu bar item config, snapshot and renderer
    Design/ Formatting/ Localization/ Support/
    Resources/            <lang>.lproj/Localizable.strings
  GuBoxUpdate/            Finds, verifies and installs new releases; only the dashboard links it
  GuBoxClean/             Finds what can go, moves it to the Trash and back; the dashboard and MCP link it
  GuBoxAgent/             What agents can use over MCP: messages, tools and what they return
  GuBoxMCP/               The MCP server, a small program around GuBoxAgent
  GuBoxBar/               Menu bar helper: status item and AppKit panel
  GuBoxScroll/            Scroll helper: event tap that flips scrolling per device
  GuBoxNotch/             Notch helper: notch windows, animation, light, buttons, tabs
  GuBoxVoice/             Voice helper: microphone in, voice filter, guBOX Mic out
  GuBoxPhone/             Speaks MTP with an Android phone and serves its files to Finder over WebDAV; takes files from the phone app, guBOX Connect, and gives it some (Link*.swift) and shows its screen (Screen*.swift)
  GuBoxAndroid/           Android helper: a small app around GuBoxPhone
  GuBoxMic/               guBOX Mic, the audio driver, in C; built by Scripts/bundle-app.sh
  GuBox/                  Dashboard app (SwiftUI)
    App/                  Entry point, composition root, dashboard window, installed features
    Navigation/           Sidebar, sections, root split view
    Features/             One folder per page (Home, MenuBar, Settings, Installed, ...)
    Components/           Reusable views: MetricCard, RingGauge, Sparkline, BarMeter, CoreGrid
    Core/                 SwiftUI design tokens and layout
Android/                  guBOX Connect, the phone app, in Java; built by Android/build.sh
Tests/GuBoxCoreTests/     Swift Testing unit tests for readers and calculations
Tests/GuBoxKitTests/      Swift Testing unit tests for shared settings
Tests/GuBoxAgentTests/    Swift Testing tests of the MCP server's messages
Tests/GuBoxUpdateTests/   Swift Testing tests that update made-up apps in a temporary folder
Tests/GuBoxCleanTests/    Swift Testing tests that clean made-up homes in a temporary folder
Tests/GuBoxVoiceTests/    Swift Testing tests for the voice filter
Tests/GuBoxPhoneTests/    Swift Testing tests with a made-up phone
Scripts/bundle-app.sh     Builds guBOX into build/, and the DMG, cask and zip into build/dist/
Scripts/release.sh        Builds a release: the DMG, and the signed files the dashboard updates from
Scripts/release-key.swift Makes the release key and signs with it
Packaging/gubox.rb        Homebrew cask template
Support/Voice/            The two models of Voice
Support/Info.plist        App bundle Info.plist template
Support/AppIcon.icns      Icon of every app, drawn from Support/Logo/gubox-icon.svg. No 16 or 32 px
                          pictures: macOS 26 would put those on a grey tile
```

### Adding a feature

1. Add a case to `AppSection` (title, symbol, availability).
2. Create `Sources/GuBox/Features/<Name>/` with its view.
3. Route the case in `RootView.page(for:)`.
4. If it keeps running in the background, give it its own executable target and
   app: add a case to `GuBoxFeature` (bundle ID, app name), return it from
   `AppSection.feature`, and add it to `Scripts/bundle-app.sh`, and to the `quit` list
   and the settings under `zap` in `Packaging/gubox.rb`.

## Localization

All UI text is in `Sources/GuBoxKit/Resources/en.lproj/Localizable.strings` and is
read through the typed `L10n` namespaces. Code never contains user-facing strings.

To add a language:

1. Copy `en.lproj` to `<code>.lproj`, for example `id.lproj` or `ja.lproj`.
2. Translate the values (right side). Keep the keys (left side) unchanged.
3. Rebuild. guBOX follows the language set in System Settings.

## Efficiency

- Always-running parts are separate AppKit-only processes; SwiftUI is loaded only
  by the dashboard, which quits when closed.
- One shared sampler for all metrics in each process.
- The menu bar panel exists only while open.
- The menu bar item has fixed-width slots and is redrawn only when a value changes.
- Refresh interval of 1, 2 or 5 seconds, with timer tolerance so macOS can coalesce wake-ups.
- Disk capacity is refreshed every 10 samples; throughput every sample.
- No animations on live values.

## License

MIT. See [LICENSE](LICENSE).

The phone app uses [ZXing](https://github.com/zxing/zxing) (Apache License 2.0) to read QR codes.
