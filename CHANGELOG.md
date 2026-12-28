# Changelog

All notable changes to `dsh-status-light` are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/).

## [1.0.0] - 2026-12-28

First public release.

### Features
- Always-on-top Windows desktop traffic light reflecting the DSH agent run state:
  `idle` (breathing), `running` (chase), `done` (green blink), `waiting` (amber blink), `error` (red blink).
- Dependency-free desktop window: PowerShell 5.1 + WinForms + `UpdateLayeredWindow` layered window.
- Settings page in the DSH Web GUI (size, brightness, glow, opacity, animation timings, hold durations)
  with a live preview for each state.
- Left-drag to move, right-click menu (close / pin / unpin), double-click to open DSH and jump to the
  session the current light colour refers to.
- Per-monitor DPI scaling and multi-monitor corner placement.

### Compatibility
- DSH 0.3.x (verified on 0.3.0-rc.1): uses `sessionProjections.getProjections()`, registers its Web route
  with `auth: 'anonymous'` plus loopback/same-origin checks, and no longer depends on the removed
  `uiSession` Client service.
- Recovers already-running turns on startup by reading each session's committed turn boundary,
  so reloading the plugin does not leave the light stuck on "idle".

### Notes
- Windows only. On other platforms the plugin loads and the settings page works, but no desktop window is created.