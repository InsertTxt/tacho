# Tacho

**How hard is your Mac working right now, and why?** Tacho answers that from the menu bar: power, CPU, memory and network, per app, with a 24-hour history and plain-language insights.

[Deutsche Fassung](README.de.md)

## Screenshots

![Tacho in the menu bar, overview open](assets/screenshots/menubar-overview.png)

![Power detail: 1-hour history, an insight with a concrete estimate, energy breakdown](assets/screenshots/details-power.png)

![Memory detail: 24-hour history with memory pressure, warning, treemap breakdown](assets/screenshots/details-memory.png)

![CPU detail: per-core load of the last 60 seconds](assets/screenshots/details-cpu.png)

All screenshots are simulated with fictional data.

## Why Tacho

Your fan spins up, the battery drains faster than usual, or the Mac feels sluggish. Activity Monitor can tell you why, but it's a big window full of numbers. Tacho is one click away in the menu bar and answers three questions:

- **What's happening now?** One large number for the selected metric, and below it the apps that cause it.
- **Since when?** A 24-hour history shows when the load started and which app was responsible.
- **What can I do?** Short insights in plain language, each with a concrete action where it helps. For example: "10 python processes from Claude have been busy for 12 min and use 9.4 of 10 cores together." Or: "At the load of the last 10 minutes the battery lasts another 2:08 h. Without Claude about 3:28 h."

Tacho also keeps your Mac awake on demand, with or without the lid closed.

## Features

**Menu bar**
- Tacho icon, optionally with the current value next to it: power (W), CPU (%), memory (GB) or network (KB/s).
- A small dot on the icon shows that Keep Awake or Run with Lid Closed is on.

**Overview** (click the icon)
- Four metrics: Power, CPU, Memory, Network. Switch with ⌘1 to ⌘4.
- The apps with the highest share, with share bars. Helper processes count toward their app: browser tabs toward the browser, Python processes started from a terminal toward that terminal.
- Background services in a single row that you can expand.
- If something needs your attention, the most important warning appears as one line.
- Keep Awake (1, 2, 4 hours or indefinitely) and Run with Lid Closed.

**Details** (click the large number)
- History of the last 15 minutes, hour or 24 hours, stacked by app.
- Insights per metric. For example: an app has used 10% of a battery charge, processes have been busy for a long time, the Mac is throttling due to heat, memory is getting low, an app keeps growing in memory, an app has transferred a lot of data.
- A breakdown that fits each metric:
  - Power: where the energy goes (apps, display & system, battery charging).
  - CPU: every core of the last 60 seconds, grouped by core type, plus the GPU.
  - Memory: a treemap of all memory, down to individual processes.
  - Network: received and sent per app.
- Per app, its processes, with how long they have been running. You can quit your own processes.

**Other**
- English and German, following your system language.
- Light and dark mode, VoiceOver, Reduce Motion.
- Optional **Lower system impact** (Settings): the 24 h history starts when the window is first opened, and background measurements (menu bar value, nettop) run at larger intervals. Background use drops to a few hundredths of a percent of one core.

## Privacy and cost

- **No network access, no account, no tracking.** The only network-related code reads traffic counters. For the per-app values Tacho keeps the system tool `nettop` running as a child process; it ends together with Tacho.
- **Nothing is written to disk.** The 24-hour history lives in memory only and is gone after a restart.
- **Low overhead** (measured on an M-series MacBook):
  - About 0.05% CPU in the background, with the menu bar value.
  - About 1% CPU while the window is open.
  - About 35 MB of memory.

## Requirements

- macOS 14 (Sonoma) or later. On macOS 26 (Tahoe) the window uses Liquid Glass; on macOS 14 and 15 it has a plain background.
- Apple Silicon or Intel Mac — the macOS 13 build is a universal binary (arm64 + x86_64)

Tacho is developed and tested on macOS 26. It builds for macOS 14 and 15, but has not been tested there yet. Reports are welcome.

## Installation

### Download (no tools needed)

1. Download `Tacho.zip` from the latest [release](../../releases/latest) and unzip it.
2. Move `Tacho.app` to your Applications folder and open it.
3. The first time, macOS says it can't verify the app. Tacho is signed locally, not notarized by Apple, which requires a paid developer account. Open System Settings › Privacy & Security, scroll down and click **Open Anyway**. You only have to do this once.

### Build from source

Building requires **Xcode 26**, also when you build for macOS 14 or 15. The Command Line Tools alone are not enough: current SwiftUI property wrappers such as `@State` are macros whose compiler plugin only ships with Xcode.

```bash
git clone https://github.com/InsertTxt/tacho.git
cd tacho
./build.sh install
```

`build.sh install` builds the app, signs it locally (ad hoc), copies it to `/Applications/Tacho.app` and launches it. Because you built it on your own Mac, Gatekeeper does not block it.

- `./build.sh` only builds the app into `build/Tacho.app`.
- `./build.sh release` additionally packs it as `build/Tacho.zip` for a GitHub release.

### Optional: measure system processes

Without help, macOS only lets an app read the energy, CPU time and memory of processes that belong to you. System processes (WindowServer, kernel_task, Spotlight and so on) would be missing.

To include them, click **Show System Processes…** at the bottom of the window and enter your administrator password once. Tacho then installs a small helper at `/Library/PrivilegedHelperTools/local.tacho.helper`:

- **Minimal:** It is about 30 lines of C (`Helper/helper.c`). It takes no arguments, reads no files and opens no network connections. It prints one line per process (energy, CPU time, memory) and exits.
- **Checked before every use:** Tacho only runs the helper if it is owned by root, grants no rights to other users and is byte-identical to the helper that was built. Its SHA-256 is compiled into the app.
- **Removable at any time:** Use Settings (gear icon) › System processes › Remove….

### Open at Login

Turn it on under Settings (gear icon) › **Open at Login**.

## Good to know

- **Keep Awake** uses a standard macOS power assertion. It needs no password and ends when you quit Tacho.
- **Run with Lid Closed** changes a system-wide setting (`pmset disablesleep`). It needs your administrator password and **stays active after a restart** until you turn it off again. A closed MacBook in a bag can get warm. Tacho shows a dot on its icon as long as it is on.
- **Values per app are measurements by macOS.** Energy and CPU time come from the kernel's counters per process, the system total from the battery's power telemetry. They match Activity Monitor closely but not to the decimal.
- **System power is a one-minute average.** macOS refreshes the battery's power telemetry only about once a minute. Tacho shows the exact average between two refreshes, marked "1‑min avg", instead of the single one-second reading the telemetry also contains.
- **Very short-lived processes are not attributed.** A process that starts and exits between two measurements (every 2 seconds with the window open, every 60 seconds in the background) leaves no counters to read. Its load is part of the Mac's total, but shows up under "Other" instead of its app. Typical cases are builds and scripts that spawn many small processes.
- **Network** counts only traffic to and from the outside, not traffic between processes on your Mac. The per-app values are somewhat lower than the total: the total is counted at the network interface and includes packet overhead and system traffic that belongs to no process.

## Uninstall

1. If you turned it on, switch off **Run with Lid Closed** first. Otherwise your Mac keeps not sleeping with the lid closed.
2. If you installed it, remove the helper: Settings › System processes › Remove….
3. Quit Tacho and delete `/Applications/Tacho.app`.

Tacho stores only a few preferences, such as the selected metric. You can delete them with `defaults delete local.tacho`.

## How it measures

| Value | Source |
|---|---|
| Energy, CPU time, memory per process | `proc_pid_rusage` (`ri_energy_nj`, user + system time, `ri_phys_footprint`) |
| Which app a process belongs to | the responsible process according to macOS, otherwise the parent process chain |
| System power, power adapter, battery | `AppleSmartBattery` (`PowerTelemetryData`: accumulated counters, averaged between refreshes; `BatteryData`) |
| CPU load, per core | `host_statistics`, `host_processor_info`; core types from the device tree |
| GPU utilization | `IOAccelerator` (`PerformanceStatistics`) |
| Memory, memory pressure, swap | `host_statistics64`, `kern.memorystatus_vm_pressure_level`, `vm.swapusage` |
| Network per process | a continuously running `nettop` (external traffic only), so closed connections still count |
| Network total | interface counters (`NET_RT_IFLIST2`, Wi-Fi, Ethernet and cellular only) |
| Heat | `ProcessInfo.thermalState` |

## Project structure

```
Sources/        SwiftUI app (menu bar, overview, detail level, measurement, insights)
Helper/         the optional root helper (C)
Icon/           app icon (Icon Composer, Liquid Glass)
build.sh        build and install without an Xcode project
Konzept-*.md    design notes (German)
```

## License

[MIT](LICENSE)
