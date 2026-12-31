# Bloody Butcher

A native GPU-accelerated Pomodoro desktop app built with the [Blood](https://github.com/anomalyco/blood) programming language and its first-party UI toolkit (`pkg/ui`, `pkg/ui.app`, `pkg/ui.desktop`).

Named after the **Bloody Butcher** heirloom tomato — *an early-ripening heirloom salad tomato prized for its rich, sweet-tart flavour and deep, blood-red interior juice*.

## Features

- **macOS Top Status Bar App** (`NSStatusBar`): Launches directly into the macOS menu bar as `🍅` and displays the live monospaced countdown (`🍅 24:59`, `🌿 04:59`, `🍅 ⏸ 24:30`) while a timer is active. Includes quick-start presets (`25:00`, `15:00`, `05:00`, `01:00`), Start/Pause/Reset/Skip controls, ticking mute toggle, **Open/Hide Window**, and **Exit Bloody Butcher**.
- **Custom GPU-Rendered Tomato Dial** (`ui.canvas`): 60 radial tick marks, sweeping crimson/sage/amber progress ring, breathing halo when active, and a botanical vine calyx emblem.
- **Pomodoro Cycle Engine**: Focus, Short Break, and Long Break phases with automatic harvest-cycle progression, `+1 min` extend, and today's harvested tomato & focus-minute counters.
- **Presets & Customization**: Built-in *Classic 25/5*, *Early 15/3*, and *Deep 50/10* presets plus per-phase duration steppers, cycle length control, and auto-start switches.
- **Native Desktop Integration** (`pkg/ui.desktop`): Native notifications on phase completion, dynamic window title, and macOS Dock countdown badge.
- **Mechanical Ticking & Harvest Chimes** (`pkg/audio.sfx` + CoreAudio): Synthesizes alternating heirloom kitchen-timer tick/tock wood-escapement beats every second and warm bell chimes on completion, with live volume control, break-ticking toggle, and one-click mute.
- **Heirloom Dark & Light Themes**: Toggle between deep *Night Garden* dark mode and warm *Sunlit Greenhouse* light mode.

## Keyboard Shortcuts

| Key | Action |
|---|---|
| `Space` | Start / Pause |
| `R` | Reset current phase |
| `S` | Skip to next phase |
| `M` | Mute / unmute ticking sound |
| `1` / `2` / `3` | Switch to Focus / Short Break / Long Break |
| `T` | Toggle Dark / Light theme |
| `,` | Toggle Settings |

## Development Environment (Nix + direnv)

This repository includes a `flake.nix` pinning the Blood `0.0.28` toolchain and a `.envrc` for automatic loading via `direnv`:

```sh
direnv allow
```

Or enter the shell directly without `direnv`:

```sh
nix develop
```

## Build, Run, and Test

```sh
# Run the native desktop app
blood run

# Build a release binary
blood build --release -o ./bloody_butcher

# Type-check, run unit & headless UI tests, and lint
blood check
blood test
blood lint
```
