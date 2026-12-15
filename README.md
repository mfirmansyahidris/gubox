# Lookout

A lightweight, native macOS app for quick system information and controls.

Lookout is built with Swift, SwiftUI and AppKit, with no third-party dependencies.
System data comes straight from Mach, `sysctl` and IOKit.

## Features

| Feature  | Status      | What it does                                                         |
| -------- | ----------- | -------------------------------------------------------------------- |
| System   | Available   | Live CPU, memory, network and disk, with hardware info               |
| Menu bar item | Available | Live stats in the menu bar and a mini dashboard panel             |
| Scroll   | Planned     | Reverse scrolling for mice while the trackpad keeps natural scrolling |
| Menu bar | Planned     | Collapse and expand menu bar icons                                    |
| Island   | Planned     | Quick tools that open from the notch                                  |

Each metric card can switch between display styles: number, number and ring,
graph, and bars (with a per-core grid for CPU). The choice is remembered.

The menu bar item is configured per metric in Settings → Menu bar item, with a live preview:

- show or hide the metric, its label and its number
- visualization: none, ring, graph, bars or pie (pie has one colored wedge per part)
- number color and visualization color, or the adaptive defaults
- left and right margin
- a threshold (a percentage, or download speed for network); above it the
  visualization switches to a warning color

Clicking the item opens a mini dashboard.

Closing the dashboard keeps Lookout running in the menu bar without a Dock icon.
The dashboard window is released when closed, so menu-bar-only use stays light.

Light and dark appearance are supported, following the system or set in Settings.

## Requirements

- macOS 14 Sonoma or later, Apple silicon
- Xcode 16 or later (Swift 6)

## Build and run

```bash
make run      # build a release .app into build/ and open it
make test     # run unit tests
make build    # debug build only
```

You can also open `Package.swift` in Xcode and run the `Lookout` scheme.

## Project structure

```
Sources/
  LookoutCore/            Platform layer, no UI
    Models/               CPUUsage, MemoryUsage, NetworkThroughput, DiskUsage, SystemInfo
    Readers/              Mach, sysctl and IOKit readers
    Calculations/         Pure math (CPU load, rates), unit tested
    Support/              History buffer, sysctl helpers
  Lookout/                SwiftUI app
    App/                  Entry point, app delegate, composition root, dashboard window
    Navigation/           Sidebar, sections, root split view
    Features/             One folder per feature (Home, System, Settings, ...)
    Components/           Reusable views: MetricCard, RingGauge, Sparkline, BarMeter, CoreGrid
    Core/                 Design tokens, formatting, settings, localization
    Resources/            <lang>.lproj/Localizable.strings
Tests/LookoutCoreTests/   Swift Testing unit tests
Scripts/bundle-app.sh     Wraps the release binary into Lookout.app
Support/Info.plist        App bundle Info.plist template
```

### Adding a feature

1. Add a case to `AppSection` (title, symbol, availability).
2. Create `Sources/Lookout/Features/<Name>/` with its view.
3. Route the case in `RootView.detail(for:)`.

## Localization

All UI text is in `Sources/Lookout/Resources/en.lproj/Localizable.strings` and is
read through the typed `L10n` namespaces. Code never contains user-facing strings.

To add a language:

1. Copy `en.lproj` to `<code>.lproj`, for example `id.lproj` or `ja.lproj`.
2. Translate the values (right side). Keep the keys (left side) unchanged.
3. Rebuild. Lookout follows the language set in System Settings.

## Efficiency

- One shared sampler for all metrics.
- The dashboard window and the menu bar panel exist only while open.
- The menu bar item has fixed-width slots and is redrawn only when a value changes.
- Refresh interval of 1, 2 or 5 seconds, with timer tolerance so macOS can coalesce wake-ups.
- Disk capacity is refreshed every 10 samples; throughput every sample.
- No animations on live values.

## License

MIT. See [LICENSE](LICENSE).
