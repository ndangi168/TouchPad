# Changelog

All notable changes to **TouchPad** are documented in this file.

## [1.0.1] - 2026-12-18

### Changed
- Distributed as a single universal `.dmg` installer (`TouchPad-macOS.dmg`).
- Improved proportional Track Slider seeking (`kMRSeekToPlaybackPosition`), coalesced low-latency hardware writes, and stricter typing protection.
- Updated website with visual feature showcases and direct `.dmg` download.

## [1.0.0] - 2026-12-18

### Added
- **Four Complete Edge Sliders**: Screen Brightness, Keyboard Brightness, Volume, Track Slider (proportional timeline scrub or track skip), and MRU App Switcher.
- **Four Double-Tap-Only Corners**: Play/Pause, Mute, Screenshot, Custom Keyboard Shortcut recorder, Mission Control, Show Desktop, and Lock Screen.
- **Force Touch Haptic Feedback**: Toggleable Small, Medium, and High tactile detents via `MTActuator`.
- **Native MacBook HUD**: System `OSDManager` chiclets plus translucent `.hudWindow` panels for App Switcher and Track Scrubbing.
- **Smart Gesture Isolation**: Normal clicks, drags, sideways cursor moves, outside-in moves, and two-finger scrolls pass through untouched; palms, modifier keys (`⌘`, `⇧`, `⌥`, `⌃`), and typing (`0.4 s` cooldown) are ignored.
- **Apple-Native SwiftUI UI**: Interactive live Touchpad Visual, adjustable edge/corner sizes, sensitivity, menu bar controls, Launch at Login, and GitHub update checker.
