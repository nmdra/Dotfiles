# Changelog
All notable changes to this configuration will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/2.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]
### Added
- YouTube-style controller layout and playback controls in `scripts/mpv-youtube-layout.lua`
- Built-in local seek previews and playlist thumbnails with preloading
- YouTube-style captions that smoothly lift above visible controls
- Smooth menu transitions, animated switches, loading dots, and eased panel scrolling
- Borderless window mode with controller resize grip and right, bottom, and corner resize zones
- Dedicated playback speed button, speed panel, and toasts for `[`/`]`, `Ctrl+[`/`Ctrl+]`, and the speed slider
- Settings menu rows for Skip silence, Stable volume, Audio normalization, Volume boost, Audio track, Subtitles/CC, and Quality
- Audio normalization cycle with `F2` and a settings submenu
- Stats for nerds panel via `Shift+i` with video, audio, cache, and playback information
- YouTube-style seek feedback overlay with double chevrons and accumulated seconds for 5, 10, and 30 second seeks
- KWin PiP integration and YouTube-style toasts for Night Color and PiP status
- `README.md` setup and configuration documentation
- `CHANGELOG.md` for tracking notable changes

### Changed
- Pinned the controller to upstream commit `4348133e145766e1a93270ba95df477a27d92815`
- Reworked controller options for `shortcuts=no`, `font=Manrope`, and local thumbnail previews
- Updated `input.conf` seek keys to route through the controller while keeping existing intervals and key repeat
- Updated `mpv.conf` for borderless playback, subtitle styling, rendering, and dynamic audio normalization
- Kept existing keyboard bindings and bundled scripts active while replacing the OSC
- Preserved KWin PiP as the only Miniplayer implementation
- Improved controller maintainability by consolidating speed handling and removing obsolete branches

### Removed
- Retired ModernZ and Thumbfast from active configuration, with backups kept outside the active config
- Removed Miniplayer, Sleep timer, and Playback speed rows from the `G` settings menu
- Removed the redundant top-right stats button
- Removed Loop and Copy controls from the floating toolbar while keeping them in More options
- Removed the legacy built-in controller PiP implementation and floating PiP button
- Removed remote URL preview support from the controller

### Fixed
- Fixed Stats for nerds freezing the overlay when `file-size`, `video-bitrate`, or `audio-bitrate` is unavailable
- Fixed rapid same-direction seek accumulation so displayed seconds match the actual seek target
- Fixed caption lifting so captions glide instead of jumping when controls appear or hide
- Fixed the playback speed label overlapping neighboring controls
