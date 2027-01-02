# mpv configuration

This is my mpv setup: [mpv YouTube Layout](https://github.com/Camren584/mpv-youtube-layout) for the on-screen controls, `vo=gpu-next` for rendering, and Lua scripts for playlists, quality selection, silence skipping, reloading, chapters, and KDE PiP.

## Highlights

- **Skip Silence** speeds through quiet audio using FFmpeg `silencedetect`, or through long gaps between text subtitle cues. Choose `Off`, `Audio`, or `Subtitles` under Settings → Skip silence. Details in [Skip silence](#skip-silence).
- **Audio normalization** keeps one filter active at a time: Loudness, Dynamic (default), Stable volume, Vocal boost, or Off. Settings → Audio normalization shows what each mode is best for. Details in [Audio normalization](#audio-normalization).
- **Stream badges** show a compact strip under the title with resolution, visual format, video codec, bitrate, audio details, and the active subtitle language. Details in [Stream badges](#stream-badges).
- **Night Color** turns off KDE Night Light while a video plays and restores it on pause or stop. Audio-only playback is left untouched.
- **Ambient border** fills empty window space with mpv's native blurred border background (`border-background=blur`). Toggle it under Settings → Ambient border.
- **KWin PiP** shrinks the video into a screen-corner miniplayer on KDE Plasma 6 Wayland, keeping it above other windows and hidden from the taskbar and Alt+Tab. It follows aspect-ratio and screen-layout changes, and restores the original geometry, maximize/fullscreen, border, and window flags on exit. Toggle it from the Miniplayer button, or use the larger **Exit PiP** button in the top-right controls while pinned.

## What this config uses

- `vo=gpu-next` with `gpu-hq` for video output.
- mpv YouTube Layout for the control bar, playlists, seek previews, speed panel, and settings panels.
- KWin PiP on KDE Plasma Wayland for the miniplayer.
- `hwdec=auto-copy-safe` for hardware decoding.
- Controller-managed audio normalization, with Dynamic (`dynaudnorm`) as the default mode.
- Minimal stream badges computed by `mpv-youtube-badges.lua` and drawn by the controller under the title.
- Skip Silence modes (`Off` / `Audio` / `Subtitles`) in playback settings.
- Ambient border uses mpv's native blurred border background (`border-background=blur`, `background-blur-radius=28`), toggled from playback settings.
- Night Color turns off KDE Night Light during video playback and restores it on pause or stop; audio-only files are left untouched.
- `shortcuts=no` in the controller, so `input.conf` and the bundled script bindings stay in charge of the keyboard.
- Built-in local seek previews and playlist covers.
- yt-dlp streams capped at 1080p (including 1080p60 and HDR); audio stays best available and local 4K playback is unaffected.

## Showcase

| Main controls, captions, and stream badges | Audio normalization modes |
| :---: | :---: |
| ![Main control bar, stream badge strip, timeline, and YouTube-style captions during anime playback](screenshots/01-main-controls.webp) | ![Audio normalization submenu showing Loudness, Dynamic, Stable volume, Vocal boost, and Off modes with hints](screenshots/02-audio-normalization.webp) |
| Playback settings: Skip silence, Audio normalization, Volume boost, Ambient border, track pickers, and Quality | More options menu: Loop, Copy transcript, Copy debug info, Keyboard shortcuts, and Stats for nerds |
| ![Playback settings panel showing Skip silence, Audio normalization, Volume boost, Ambient border, Audio track, Subtitles/CC, and Quality rows](screenshots/03-playback-settings.webp) | ![More options context menu with Loop, Copy transcript, Copy debug info, Keyboard shortcuts, and Stats for nerds](screenshots/04-more-options.webp) |
| Playback speed panel with slider, presets, ± buttons, and active-speed marker | Fast-forward seek overlay showing a 20-second jump and timeline marker |
| ![Playback speed panel with 1.25x speed active, slider, ± buttons, and preset buttons](screenshots/05-speed-panel.webp) | ![Fast-forward overlay showing a 20-second seek icon, +20 timeline marker, and stream badges during anime playback](screenshots/06-fast-forward.webp) |
| In this video: Chapters panel with thumbnails, timecodes, and chapter actions | In this video: Transcript panel with timed dialogue lines and active-line highlight |
| ![Chapters side panel showing Part 1, Intro, Part 2, and Credits with thumbnails and timecodes](screenshots/07-chapters-panel.webp) | ![Transcript side panel showing timed dialogue lines with the active line highlighted](screenshots/08-transcript-panel.webp) |

## Controls

The main control bar includes Autoplay, Save screenshot, In this video, Subtitles/CC, Speed, Settings, Miniplayer, Theater, Fullscreen, and More options buttons. The speed button shows the current speed and opens a panel with a slider, ± buttons, and presets. Non-1× speeds get a red underline. More options opens with right-click or `MENU` and includes Copy transcript. In this video opens the Timeline, Chapters, and Transcript side panel; seeking shows a fast-forward/rewind feedback overlay with the jump amount.

To check keybindings while playing, open **More options** (right-click the video or press `MENU`) and choose **Keyboard shortcuts**. The panel is built from `input.conf` and the loaded scripts, so it always reflects the active bindings.

## Scripts

- `mpv-youtube-layout.lua`: primary controller (pinned to commit `4348133`) with the YouTube-style control bar, built-in seek previews and playlist covers, speed and volume sliders, chapters, settings, stats, badges, and More videos.
- `mpv-youtube-badges.lua`: minimal stream-badge metadata script linked to the controller through `user-data/youtube_badges/list`.
- `playlistmanager.lua`: visual playlist with sort, shuffle, remove, and save.
- `quality-menu.lua`: yt-dlp format picker with a 1080p video cap, an **Auto** row, and separate audio and video handling.
- `skipsilence.lua`: Off, Audio (`silencedetect`), and Subtitles (cue-gap) silence skipping; configured in `script-opts/skipsilence.conf`.
- `betterchapters.lua`, `reload.lua`, `seek-to.lua`, `autoload.lua`, `night-color.lua`: chapter navigation, stream reload, timestamp jump, neighboring-file playlist loading, and KDE Night Light control.
- `kwin-pip.lua`: KDE Plasma 6 Wayland picture-in-picture and always-on-top miniplayer; configured in `script-opts/kwin-pip.conf`. Uses `qdbus6`/`qdbus` plus a tiny per-process Python/D-Bus acknowledgement helper to verify KWin actions and restore the saved window state.

## Controller configuration

`script-opts/mpv-youtube-layout.conf`:

```ini
shortcuts=no
font=Manrope
badges=yes
thumbnails=yes
preloadThumbnails=yes
thumbnailSize=360
```

- `shortcuts=no` leaves keyboard input to `input.conf` and the bundled scripts. Mouse controls on the video and timeline still work.
- `badges=yes` shows the compact stream badge strip under the title.
- `thumbnails=yes` enables local seekbar previews and playlist covers.
- `preloadThumbnails=yes` preloads thumbnails around the timeline and in the playlist.
- `thumbnailSize=360` sets the thumbnail cache width in pixels.
- KWin PiP is the only miniplayer implementation.
- Seek previews decode local files only. Remote URL previews are not supported.

### Stream badges

`mpv-youtube-badges.lua` publishes a compact badge list under the title, and the controller renders it with the same pills, inline vector icons, font, and fade behavior as the rest of the UI. Empty categories are omitted.

- **Resolution:** `4K`, `1440p`, `1080p`, `720p`, `576p`, `480p`, `360p`, `240p`, or `144p`.
- **Visual:** `HDR10`, `HLG`, or `10-BIT`; SDR and 8-bit stay hidden.
- **Video codec:** `AV1`, `HEVC`, `AVC`, or `VP9`.
- **Bitrate:** video bitrate from the current track or yt-dlp metadata, falling back to average file bitrate for local files (audio bitrate for audio-only files). Hidden when unavailable.
- **Audio:** codec + multichannel layout + language, for example `AAC 5.1 EN`. Stereo `2.0` is omitted.
- **Subtitles:** the active subtitle language with the CC icon, or `CC` if the track has no language tag.

Only reliably available metadata is shown. Filename-derived quality tags, streaming services, IMAX, Dolby Atmos/DTS:X, and flags are intentionally excluded. The strip shows at most six pills, drops lower-priority pills when width is tight, hides in PiP, stats, and very narrow windows, and fades with the controls.

### Playback settings

- Skip silence opens a submenu with Off, Audio, and Subtitles, checkmarks, and a one-line best-for caption under each mode. The active mode appears on the row, and the last active mode is remembered when toggling it back on.
- Audio normalization opens a submenu with checkmarks and a one-line best-for caption under each mode. The current mode appears on the row.
- Ambient border switches mpv's native blurred border background (`border-background=blur`, tuned by `background-blur-radius=28` in `mpv.conf`) on and off. Off uses a solid border color. It requires `vo=gpu-next` and shows a toast if the property is unavailable.
- Volume boost raises the volume ceiling to 200%.
- Audio track, Subtitles/CC, and Quality open selection submenus with the current choice shown on the right. Quality hides remote tracks above 1080p and offers **All streaming formats…** when yt-dlp format data is present.
- Streaming quality is capped at 1080p by default in `mpv.conf`, `script-opts/ytdl_hook.conf`, and `script-opts/quality-menu.conf`. The manual `*-ytdl` profiles use the same cap; local files and rendering profiles are unchanged.
- Changing audio normalization only replaces known normalization filters, so Skip Silence keeps its detection filter.
- Miniplayer, Sleep timer, and Playback speed are not in this menu. PiP lives on the Miniplayer button; speed has its own button and panel.
- Stats for nerds is available from More options.

### Audio normalization

The controller owns audio normalization as one group. Only one mode is active at a time, switching modes replaces the previous filter instead of stacking filters, and the selected mode is reapplied when the next file loads. Choose a mode from Settings → Audio normalization.

| Mode | FFmpeg filter | Behavior | Best for |
| :--- | :--- | :--- | :--- |
| Loudness | `loudnorm=I=-16:TP=-3:LRA=4` | EBU R128 loudness normalization: targets -16 LUFS, caps true peaks at -3 dBTP, and narrows loudness variation to a 4 LU range. | Mixed sources and dialogue where consistent perceived loudness matters. |
| Dynamic (default) | `dynaudnorm=f=75:g=25:p=0.55` | Adjusts gain with 75 ms frames and a 25-frame smoothing window. Peak target is 0.55 (about -5.2 dBFS), which leaves extra headroom. | General playback with uneven volume. |
| Stable volume | `dynaudnorm=f=150:g=9` | Uses 150 ms frames, 9-frame smoothing, and the default 0.95 peak target (about -0.45 dBFS). Output stays louder and steadier, but background noise can come up. | Quiet dialogue or sources with large volume swings. |
| Vocal boost | `highpass=f=80,equalizer=f=250:t=q:w=1:g=-2,equalizer=f=2500:t=q:w=1.2:g=4,equalizer=f=4500:t=q:w=1.5:g=2,dynaudnorm=f=150:g=9:p=0.8` | Cuts rumble below 80 Hz, cuts 250 Hz by 2 dB, boosts 2.5 kHz by 4 dB and 4.5 kHz by 2 dB, then normalizes with 150 ms frames, 9-frame smoothing, and a 0.8 peak target (about -1.9 dBFS). | Speech, lectures, and dialogue that needs clearer vocals. |
| Off | none | Skips all normalization filters and keeps the source dynamics and loudness relationships. | Music, already well-mastered content, or untouched audio. |

- Loudness is loudness-based (LUFS). Dynamic, Stable volume, and Vocal boost use peak-based dynamic normalization (`dynaudnorm`).
- Dynamic and Stable volume differ mainly in frame size, smoothing window, and peak target. Stable volume is louder and more aggressive.
- Vocal boost adds EQ around the dynamic normalizer to emphasize speech.
- Normalization only changes the gain and filter chain. mpv's regular volume control still applies.

### Skip silence

Skip Silence is one script (`scripts/skipsilence.lua`) with two detectors. Only one mode is active at a time, selected from Settings → Skip silence.

| Mode | Detection | Best for |
| :--- | :--- | :--- |
| Audio | FFmpeg `silencedetect` audio filter with the existing threshold, ramp, and speed options. | Noisy audio or videos without text subtitles. |
| Subtitles | Gaps between text subtitle cues from `sub-lines`, with a speed ramp and a lead-out before the next cue. | Clean text captions; skips gaps that contain only music or ambient audio. |
| Off | No skipping. | Original playback. |

Subtitle mode only skips when the next cue is known and the gap meets `sub_min_gap`; it does nothing when subtitles are missing or bitmap-only. Subtitle tuning lives in `script-opts/skipsilence.conf` (`sub_min_gap`, `sub_lead_out`, `sub_startdelay`, `sub_refresh_interval`). Audio threshold bindings and tuning remain unchanged.

### Speed panel and animations

- The right-side speed button opens the standalone Playback speed panel. Back closes it through `menu(nil)`.
- Menu pages slide and fade over 0.17s when moving between settings and submenus. Switches animate, loading dots pulse, and menu and panel scrollbars ease into place.
- The chapters, timeline, and transcript side panels scroll in fractional rows clipped to the content area, so wheel and scrollbar input moves smoothly instead of stepping row by row.
- The speed label matches the weight of the toolbar icons and shrinks only for longer values such as `1.25×`.

## Subtitle style

Subtitles use the YouTube-style caption look from `mpv.conf`:

- Font: `Noto Sans Medium`, 36 px at 720p, scaling with window height.
- Color: white text in a 75% opaque black box (`#BF000000`), with 5 px padding and no outline.
- Placement: centered at the bottom with 36 px bottom margin and 80 px side margins. Long lines wrap into balanced lines.
- Controls: the controller lifts captions above the timeline while its controls are visible and moves them back when the controls hide.
- ASS subtitles: `sub-ass-override=force` normalizes styled ASS subtitles to the same look. For the original positioning and effects in heavily typeset anime, change it to `scale`.

## Notes

- Seek previews use a background `mpv` process and cache images under `/tmp`. The cache is cleared when mpv exits.
- The controller uses its own red seekbar styling by default. To get the previous amber accent back, add `seekbarFgColor=429CE3` to the controller config.
- `border=no` gives an edge-to-edge window with the controller's custom top-right window buttons. Resize with the bottom-right grip, the right, bottom, and corner resize zones, Meta + right-drag over the video, or set `border=yes` to use the native KDE titlebar and resize borders.

## Files

```text
mpv/
├── mpv.conf              # rendering, playback, and script settings
├── input.conf            # custom keybindings
├── README.md
├── CHANGELOG.md
├── scripts/
│   ├── autoload.lua
│   ├── betterchapters.lua
│   ├── kwin-pip.lua
│   ├── mpv-youtube-badges.lua
│   ├── mpv-youtube-layout.lua
│   ├── night-color.lua
│   ├── playlistmanager.lua
│   ├── quality-menu.lua
│   ├── reload.lua
│   ├── seek-to.lua
│   └── skipsilence.lua
├── script-opts/
│   ├── autoload.conf
│   ├── console.conf
│   ├── kwin-pip.conf
│   ├── mpv-youtube-layout.conf
│   ├── playlistmanager.conf
│   ├── quality-menu.conf
│   ├── reload.conf
│   ├── skipsilence.conf
│   └── ytdl_hook.conf
└── screenshots/
    ├── 01-main-controls.webp
    ├── 02-audio-normalization.webp
    ├── 03-more-options.webp
    └── 04-speed-panel.webp
```

## Credits

- **mpv YouTube Layout** by [Camren584](https://github.com/Camren584/mpv-youtube-layout): YouTube-style controller with built-in seek previews and playlist covers. This setup uses commit `4348133`; newer versions are on the [releases page](https://github.com/Camren584/mpv-youtube-layout/releases/latest).
- **mpv-osc-tethys** by [Zren](https://github.com/Zren/mpv-osc-tethys): upstream project that mpv YouTube Layout is forked from.
