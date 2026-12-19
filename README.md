<p align="center">
  <img src="docs/icon.png" alt="Pulse app icon" width="160">
</p>

<h1 align="center">Pulse</h1>

<p align="center">
  <b>Feel the heartbeat of your Mac.</b><br>
  Lightweight. Real-time. Native.
</p>

A small, open-source performance monitor for Apple Silicon Macs. It lives in the menu bar.

<p align="center">
  <img src="docs/screenshots/menubar.png" alt="Pulse menu bar items: CPU 27%, RAM 81%, temperature 48°, GPU 10%" width="580">
</p>

<p align="center">
  <img src="docs/screenshots/hover-ram.png" alt="Hover card for RAM showing total, used and available memory with a usage bar" width="366">
</p>

- **Menu bar:** each reading is its own item, side by side: CPU %, RAM, CPU temperature, GPU % and more. You turn each one on or off and choose the order.
- **Hover cards:** rest the pointer on any item to see its details, such as total, used and available memory for RAM.
- **Dropdown:** click any item to see cards with mini graphs and the top processes. Each process has a quit button.
- **Dashboard:** history charts for the last 10 minutes, per-core bars, memory breakdown, every temperature sensor, fans, power, battery, network and disk.

## What it shows

| Reading | Details |
|---|---|
| CPU | Total, user/system, performance vs efficiency cores, each core, load average |
| Memory | Used (as % or GB), app / wired / compressed / cached, **memory pressure**, swap |
| Temperature | CPU average and hottest sensor, GPU, macOS thermal state (throttling), every sensor |
| GPU | Utilization, renderer/tiler, GPU memory in use |
| Power | Whole-Mac watts, CPU / GPU / Neural Engine / DRAM watts |
| Fans | RPM and maximum, or "No fan" on fanless Macs |
| Battery | Charge, charging/draining watts, time left, health, cycle count |
| Network | Download/upload speed, totals since boot |
| Disk | Read/write speed, free space |
| Processes | Top CPU and memory users. Apps quit normally; other processes get SIGTERM after you confirm |

Everything is read as a normal user: no admin password, helper tool or `sudo powermetrics`.

## Lightweight by design

Pulse is meant to stay out of the way. With the default four menu bar items at a 1-second refresh, it uses about **1% of one CPU core** on an M2 (measured over 60 s with `ps`) and 30–45 MB of memory. Reading the sensors is about 0.2% of that; the rest is macOS redrawing the menu bar items. A 2- or 5-second refresh lowers it proportionally.

- **Reads only what is visible.** Each sampler runs only while one of its readings is on screen. The process list runs only while the dropdown or the Processes page is open.
- **Opens things once.** The SMC connection, sensor clients, IOKit handles and power subscriptions are kept open between ticks.
- **Uses the cheapest source.** CPU temperature uses SMC keys (about 0.2 ms each, 4 per tick in rotation) instead of IOHID sensors (about 1.4 ms each). The full sensor list is read only on the Sensors page. The per-part power breakdown is read only while the dropdown or dashboard is open.
- **One low-priority timer.** A single utility-QoS timer with leeway, so macOS can coalesce wake-ups.
- **Redraws only on change.** Menu bar items are AppKit buttons sized to their text. They update only when the text changes, and their width is reset only when the number of characters changes (a variable-width item would make macOS re-lay out the menu bar on every change). The dropdown and dashboard views are destroyed when closed. The dashboard stops sampling when its window is hidden.
- **Backs off when idle.** Sampling pauses while the display sleeps or the screen is locked. In Low Power Mode it refreshes at most every 3 seconds.
- **No disk or network activity.** History is kept in memory only. Nothing is logged per tick and there is no analytics or update check.

Measure it yourself:

```bash
make benchmark      # times every sampler for 30 s and prints the values it read
```

## Tech used

<table align="center">
  <tr>
    <td align="center" width="200">
      <img src="docs/tech/swift.gif" alt="Swift logo" width="110"><br>
      <b>Swift</b><br>
      <sub>SwiftUI, AppKit and Swift Charts for the app; samplers, models and tests</sub>
    </td>
    <td align="center" width="200">
      <img src="docs/tech/c.gif" alt="C logo" width="110"><br>
      <b>C</b><br>
      <sub>Low-level readers: SMC, IOHID sensors, IOReport power, network and process stats</sub>
    </td>
  </tr>
</table>

Built with Swift Package Manager, with no third-party dependencies.

## Install

Download `Pulse-x.y.z.dmg` from [Releases](../../releases), open it, and drag Pulse to Applications.

If a release isn't notarized, macOS will block it the first time. Right-click Pulse in Applications, choose **Open**, then confirm. Or allow it under System Settings → Privacy & Security.

Requires macOS 14 or later on an Apple Silicon Mac.

## Build from source

Needs the Xcode command line tools (Swift 5.10+). No other dependencies.

```bash
make run        # build build/Pulse.app and open it
make test       # unit tests
make dmg        # build/Pulse-<version>.dmg (ad-hoc signed)
make icon       # redraw Support/AppIcon.icns from Scripts/draw-icon.swift
```

For a signed, notarized DMG:

```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=my-profile make dmg
```

`NOTARY_PROFILE` is a profile saved with `xcrun notarytool store-credentials`. The GitHub release workflow does the same when the signing secrets listed in `.github/workflows/release.yml` are set. Pushing a `v*` tag publishes the DMG to a GitHub Release.

`Pulse --previews <folder>` saves PNGs of the menu bar items, dropdown, dashboard pages and settings. It's useful for checking layout and making screenshots.

## Project layout

```
Sources/CPulse/      C readers: IOHID temperatures, SMC, IOReport energy, network counters, processes
Sources/PulseCore/   Samplers, models, history ring buffers, formatting (unit-tested)
Sources/Pulse/       The app: status items, dropdown, dashboard, settings
Scripts/             bundle.sh, make-dmg.sh, make-icon.sh (+ draw-icon.swift)
```

## Notes

- Pulse uses private macOS interfaces (IOHID temperature sensors, IOReport, SMC), as other Mac monitors do. That is why it isn't sandboxed and can't be in the Mac App Store. If a future macOS removes one, that reading shows "–" instead of crashing.
- Processes owned by other users (root daemons, `WindowServer`) can't be inspected without admin rights, so they aren't listed.
- Fan control is deliberately not included. Pulse only reads.

## License

MIT

<p align="center">Built with ❤️</p>

<p align="center">
  <a href="https://www.buymeacoffee.com/alialdahmani"><img src="https://img.buymeacoffee.com/button-api/?text=Buy%20me%20a%20coffee&emoji=&slug=alialdahmani&button_colour=FFDD00&font_colour=000000&font_family=Cookie&outline_colour=000000&coffee_colour=ffffff" alt="Buy me a coffee" /></a>
</p>
