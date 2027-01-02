# Changelog

All notable changes to this configuration are recorded here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/2.0.0/), and this project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [2027-01-02]

### Added

- Added `mpv-youtube-badges.lua` to publish a minimal stream-badge list through `user-data/youtube_badges/list`
- Added a compact badge strip under the title with matching inline vector icons for resolution, HDR/10-bit, video codec, audio codec/channels/language, and active subtitle language
- Added a bitrate badge with a matching inline waveform icon, using track/yt-dlp metadata or average local file bitrate
- Added `badges=yes` to `script-opts/mpv-youtube-layout.conf` and documented badge behavior in `README.md`

### Changed

- Replaced the codec badge icon with a filmstrip/play glyph and raised the badge cap from five to six pills
- Aligned the title, window controls, and Exit PiP pill on the top row with dark translucent pill backgrounds and a width-fitted title pill
- Updated controller icons to YouTube player and Material geometry, adding dedicated PiP exit and theater mode icons while keeping the classic camera icon for Save screenshot
- Increased ambient border `background-blur-radius` to 90

### Removed

- Removed Save screenshot from the More options menu while keeping the toolbar button and shortcut

### Fixed

- Prevented Night Color flicker while scrubbing the seekbar by debouncing pause changes and ignoring the controller's transient seek pause

## [2026-12-30]

### Changed

- KWin PiP now restores the original maximize/fullscreen state, window borders, skip flags, keep-below state, and desktop state on unpin, and can optionally restore the original desktop with `restore_desktop=yes`
- KWin PiP uses KWin's `noBorder` instead of toggling mpv's `border` option, avoiding geometry drift between pin and unpin
- KWin PiP follows aspect-ratio changes across playlist items and repositions itself when the output, screen layout, or desktop changes
- KWin PiP replaces the shell/qdbus sleep runner with direct async DBus calls and a small per-process D-Bus acknowledgement helper for verified success/failure
- The controls overlay shows a prominent `Exit PiP` button in the top-right while pinned, with a larger click target and shortened title to avoid overlap

### Fixed

- Failed pin/unpin calls now roll back mpv options and window state instead of leaving mpv borderless or reporting PiP as active when it is not
- KWin script failures and missing mpv windows are now detected instead of silently succeeding
- KWin restarts while pinned no longer lose the original window geometry, because mpv keeps the saved state for unpin
- Temp script and helper files are cleaned up on errors and exit, and config geometry values are clamped to valid ranges

## [2026-12-29]

### Added

- YouTube-style controller layout and playback controls in `scripts/mpv-youtube-layout.lua`
- Local seek previews and playlist thumbnails with preloading
- YouTube-style captions that lift above visible controls
- Animated menu transitions, switches, loading dots, and eased panel scrolling
- Borderless window mode with the controller resize grip and right, bottom, and corner resize zones
- Speed button and panel, with toasts for `[` / `]`, `Ctrl+[` / `Ctrl+]`, and the speed slider
- Settings rows for Skip silence, Audio normalization, Volume boost, Audio track, Subtitles/CC, and Quality
- Audio normalization mode cycle with `F2` and a submenu with best-for hints
- Stats for nerds via `Shift+i`, with video, audio, cache, and playback data
- Seek feedback overlay with double chevrons and accumulated seconds for 5, 10, and 30 second seeks
- KWin PiP integration and YouTube-style toasts for Night Color and PiP status
- README configuration and usage docs with showcase screenshots, plus this changelog
- `script-opts/quality-menu.conf` for Quality Menu layout, sorting, timeout, caching, and the 1080p cap
- **All streaming formats…** row in the controller `G` → Quality menu, opening Quality Menu when yt-dlp data is available
- Explicit **Auto** row in Quality Menu to reset the manual yt-dlp format override
- Ambient border switch under **G** → Settings using mpv's native `border-background=blur` and tuned `background-blur-radius`
- Subtitle-gap skip-silence detector in the merged `scripts/skipsilence.lua`, with **Off**, **Audio**, and **Subtitles** modes and best-for hints in Settings
- Documented `script-opts/skipsilence.conf` with audio defaults and subtitle-gap tuning

### Changed

- Pinned the controller to upstream commit `4348133e145766e1a93270ba95df477a27d92815`
- Configured the controller with `shortcuts=no`, `font=Manrope`, and local thumbnail previews
- Routed seek keys in `input.conf` through the controller while keeping the existing intervals and key repeat
- Updated `mpv.conf` for borderless playback, subtitle styling, and rendering; removed the default audio filter so the controller owns normalization
- Kept the existing keyboard bindings and bundled scripts active while replacing the OSC
- Kept KWin PiP as the only miniplayer implementation
- Moved Copy transcript to More options and moved Save screenshot and In this video to the main control bar
- Consolidated speed handling in the controller and removed obsolete branches
- Moved audio normalization into one controller-managed group with Loudness, Dynamic, Stable volume, Vocal boost, and Off modes, defaulting to Dynamic
- Capped yt-dlp streams at 1080p in the default `ytdl-format`, Quality Menu video list, controller Quality track list, and manual `*-ytdl` profiles while keeping local 4K playback unchanged
- Hardened `script-opts/ytdl_hook.conf` with query/fragment-aware direct media exclusions and explicit format/thumbnail/manifest options
- Improved Quality Menu muxed video+audio switching, disabled labels, fetch failure retry, stale-result and nil guards, and bounded URL cache
- Streamlined the README with a text file-tree diagram, in-player shortcut guidance, and a KWin PiP highlight
- Turned **Skip silence** into a mode submenu like **Audio normalization**; `F11` toggles Off ↔ last active mode, and audio mode keeps the existing filter behavior
- Shortened the Subtitle skip-silence hint so it fits in Settings, added immediate Skip silence feedback, cached menu rows, and sped up subtitle-cue lookup and refresh
- Gave Ambient border its own screen-with-rays icon in Settings and toggle feedback, replacing the generic window frame

### Removed

- Removed ModernZ and Thumbfast
- Removed the unused Audio Visualizer script, the leftover ModernZ icon font, old configuration backups, and obsolete uosc and playlist message integrations
- Removed the floating controller toolbar above the main control bar. Loop and web URL Copy actions remain in More options.
- Removed Miniplayer, Sleep timer, and Playback speed rows from the `G` settings menu
- Removed the redundant top-right Stats for nerds button
- Removed the legacy built-in controller PiP implementation and floating PiP button
- Removed remote URL preview support from the controller
- Removed **Copy file path** and **Copy path with timestamp** from More options; web playback keeps **Copy video URL** and **Copy URL at current time**

### Fixed

- Stats for nerds no longer freezes when `file-size`, `video-bitrate`, or `audio-bitrate` is unavailable
- Skip silence no longer reports unavailable or stays off after toggling, and the old script OSD no longer duplicates the controller toast
- Rapid same-direction seeks now accumulate so the displayed seconds match the actual target
- Captions lift smoothly instead of jumping when controls appear or hide
- The playback speed label no longer overlaps neighboring controls
- Quality Menu reload-resume now preserves pause state, cancels stale seek callbacks, and skips seeks on live streams
