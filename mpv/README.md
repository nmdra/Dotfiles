# mpv configuration

This is my mpv setup: [mpv YouTube Layout](https://github.com/Camren584/mpv-youtube-layout) for the on-screen controls, `vo=gpu-next` for rendering, and Lua scripts for playlists, quality selection, silence skipping, reloading, chapters, and KDE PiP.

## Highlights

- **Skip Silence** speeds through quiet audio using FFmpeg `silencedetect`, or through long gaps between text subtitle cues. Choose `Off`, `Audio`, or `Subtitles` under `G` → Skip silence and press `F11` to toggle the last active mode. Details in [Skip silence](#skip-silence).
- **Audio normalization** keeps one filter active at a time: Loudness, Dynamic (default), Stable volume, Vocal boost, or Off. `F2` cycles modes, and `G` → Audio normalization shows what each mode is best for. Details in [Audio normalization](#audio-normalization).
- **Night Color** turns off KDE Night Light while a video plays and restores it on pause or stop. Audio-only playback is left untouched.
- **Ambient border** fills empty window space with mpv's native blurred border background (`border-background=blur`). Toggle it under `G` → Settings → Ambient border.

## What this config uses

- `vo=gpu-next` with `gpu-hq` for video output.
- mpv YouTube Layout for the control bar, playlists, seek previews, speed panel, and settings panels.
- KWin PiP on KDE Plasma Wayland for the miniplayer.
- `hwdec=auto-copy-safe` for hardware decoding.
- Controller-managed audio normalization, with Dynamic (`dynaudnorm`) as the default mode.
- Skip Silence modes (`Off` / `Audio` / `Subtitles`) in playback settings.
- Ambient border uses mpv's native blurred border background (`border-background=blur`, `background-blur-radius=28`), toggled from playback settings.
- Night Color turns off KDE Night Light during video playback and restores it on pause or stop; audio-only files are left untouched.
- `shortcuts=no` in the controller, so `input.conf` and the bundled script bindings stay in charge of the keyboard.
- Built-in local seek previews and playlist covers. Thumbfast is no longer used.
- yt-dlp streams capped at 1080p (including 1080p60 and HDR); audio stays best available and local 4K playback is unaffected.

## Showcase

| Main controls and captions | Audio normalization modes |
| :---: | :---: |
| ![Main control bar, timeline, and YouTube-style captions during anime playback](screenshots/01-main-controls.webp) | ![Audio normalization submenu showing Loudness, Dynamic, Stable volume, Vocal boost, and Off modes with hints](screenshots/02-audio-normalization.webp) |
| More options menu: Copy transcript, screenshot, debug info, shortcuts, and stats | Playback speed panel with slider, presets, ± buttons, and active-speed marker |
| ![More options context menu with Copy transcript and other actions](screenshots/03-more-options.webp) | ![Playback speed panel with 1.25x speed active and preset buttons](screenshots/04-speed-panel.webp) |

Screenshots were captured from *Sousou no Frieren* using this configuration.

## Keybindings

### Playback and navigation

| Key | Action |
| :--- | :--- |
| `SPACE` | Toggle pause |
| `f` | Toggle fullscreen |
| `m` | Mute or unmute |
| `UP` / `DOWN` | Adjust volume |
| `[` / `]` | Change speed by ±0.25, with a toast |
| `Ctrl + [` / `Ctrl + ]` | Fine speed adjustment, ±0.05 |
| `{` / `}` | Reset speed to 1.0 |
| `q` | Quit and save position |
| `Shift+q` | Quit without saving position |

### Seeking

| Key | Interval |
| :--- | :--- |
| `LEFT` / `RIGHT` | 5 seconds |
| `Ctrl + LEFT` / `Ctrl + RIGHT` | 10 seconds |
| `Shift + UP` / `Shift + DOWN` | 30 seconds |
| `Ctrl + UP` / `Ctrl + DOWN` | Previous or next subtitle |

Seeks show double chevrons and the amount moved (`5 seconds`, `10 seconds`, `30 seconds`). Repeated presses in the same direction add up, the overlay fades after release, and a red pill marks the target on the timeline.

### UI and scripts

| Key | Action |
| :--- | :--- |
| `v` | Open or close the More videos playlist (YouTube Layout) |
| `G` | Open playback settings (YouTube Layout) |
| `H` | Open the chapters panel (YouTube Layout) |
| `x` | Show controls (YouTube Layout) |
| `Shift+i` | Stats for nerds: video, stream, codec, cache, and playback info (YouTube Layout) |
| `i` | Toggle the KWin PiP miniplayer on KDE Wayland |
| `Ctrl+p` | KWin PiP toggle (`kwin_pip/toggle`) |
| `Ctrl+t` | Toggle the pinned always-on-top miniplayer in KWin PiP |
| `Shift+ENTER` | Open the Playlist Manager visual playlist with sort, remove, and save controls |
| `ENTER` | Open the Playlist Manager visual playlist |
| `F` / `Ctrl+f` | Change video quality (Quality Menu) |
| `Alt+f` | Change audio quality (Quality Menu) |
| `F11` | Toggle Skip Silence: Off ↔ last active mode (default Audio) |
| `t` | Jump to an absolute timestamp (Seek To) |
| `F5` / `Ctrl+r` | Reload a stuck stream (Reload) |
| `PGUP` / `PGDWN` | Previous or next chapter (Better Chapters) |

The main control bar includes Autoplay, Save screenshot, In this video, Subtitles/CC, Speed, Settings, Miniplayer, Theater, Fullscreen, and More options buttons. The speed button shows the current speed and opens a panel with a slider, ± buttons, and presets. `[` and `]` show a Playback speed toast, and non-1× speeds get a red underline. More options opens with right-click or `MENU` and includes Copy transcript.

### Video and audio filters

| Key | Action |
| :--- | :--- |
| `b` | Toggle debanding |
| `B` | Cycle deband strength: light, medium, heavy |
| `F2` | Cycle audio normalization: Loudness, Dynamic, Stable volume, Vocal boost, Off |
| `Ctrl+Alt+r` | Rotate video: 90°, 180°, 270°, 0° |

## Scripts

- `scripts/mpv-youtube-layout.lua`: primary controller, pinned to commit `4348133`. Provides the YouTube-style control bar, built-in seek previews and playlist covers, speed and volume sliders, chapters, settings, stats, and the More videos panel.
- Playlist Manager: sorts, shuffles, removes, and saves playlists.
- Quality Menu: switches yt-dlp formats for web streams using `script-opts/quality-menu.conf`. Video formats are capped at 1080p, an explicit **Auto** row resets the manual yt-dlp override, and muxed video+audio formats are handled separately from video-only and audio-only tracks. The controller's own Quality menu switches between tracks already loaded by mpv; when yt-dlp data is available it adds **All streaming formats…** to open Quality Menu for the full 1080p-capped format list.
- Skip Silence: one script with audio-filter and subtitle-gap detectors. Choose Off, Audio, or Subtitles from `G` → Skip silence; `F11` toggles Off and the last active mode. Audio mode keeps the existing `silencedetect` filter behavior, while Subtitles mode uses text subtitle cue gaps. Configure both in `script-opts/skipsilence.conf`.
- Better Chapters: chapter navigation across files.
- Reload: reloads streams that stop buffering.
- Night Color: disables KDE Night Light during video playback and restores it on pause or stop. Audio-only files are left untouched. Status messages use the controller toast.
- Autoload: adds neighboring files to the playlist, where they appear in the controller's More videos panel.
- Seek To: jumps to an absolute timestamp with `t`.
- KWin PiP (`kwin-pip`): picture-in-picture and always-on-top on KDE Plasma 6 Wayland. It watches mpv's `ontop` property (`Ctrl+t`, `Ctrl+p`, `i`, or the Miniplayer button) and asks KWin to keep the window above others, show it on all desktops, hide it from the taskbar and Alt+Tab, and shrink it into a screen corner at the video aspect ratio. Status messages use the controller toast. Configure it in `script-opts/kwin-pip.conf`.

ModernZ and Thumbfast were replaced by the controller and its built-in seek previews.

## Controller configuration

`script-opts/mpv-youtube-layout.conf`:

```ini
shortcuts=no
font=Manrope
thumbnails=yes
preloadThumbnails=yes
thumbnailSize=360
```

- `shortcuts=no` leaves keyboard input to `input.conf` and the bundled scripts. Mouse controls on the video and timeline still work.
- `thumbnails=yes` enables local seekbar previews and playlist covers.
- `preloadThumbnails=yes` preloads thumbnails around the timeline and in the playlist.
- `thumbnailSize=360` sets the thumbnail cache width in pixels.
- KWin PiP is the only miniplayer implementation. The controller's old built-in PiP code and floating PiP button are gone.
- Seek previews decode local files only. Remote URL previews are not supported.

### Playback settings (`G`)

- Skip silence opens a submenu with Off, Audio, and Subtitles, checkmarks, and a one-line best-for caption under each mode. The active mode appears on the row, and `F11` toggles Off ↔ the last active mode (default Audio).
- Audio normalization opens a submenu with checkmarks and a one-line best-for caption under each mode. The current mode appears on the row, and `F2` cycles through all modes.
- Ambient border switches mpv's native blurred border background (`border-background=blur`, tuned by `background-blur-radius=28` in `mpv.conf`) on and off. Off uses a solid border color. It requires `vo=gpu-next` and shows a toast if the property is unavailable.
- Volume boost raises the volume ceiling to 200%.
- Audio track, Subtitles/CC, and Quality open selection submenus with the current choice shown on the right. Quality hides remote tracks above 1080p and offers **All streaming formats…** when yt-dlp format data is present.
- Streaming quality is capped at 1080p by default in `mpv.conf`, `script-opts/ytdl_hook.conf`, and `script-opts/quality-menu.conf`. The manual `*-ytdl` profiles use the same cap; local files and rendering profiles are unchanged.
- Changing audio normalization only replaces known normalization filters, so Skip Silence keeps its detection filter.
- Miniplayer, Sleep timer, and Playback speed are not in this menu. PiP lives on the Miniplayer button and `i` / `Ctrl+p`; speed has its own button and panel.
- Stats for nerds is available from `Shift+i` and More options.

### Audio normalization

The controller owns audio normalization as one group. Only one mode is active at a time, switching modes replaces the previous filter instead of stacking filters, and the selected mode is reapplied when the next file loads. Choose a mode from `G` → Audio normalization or press `F2` to cycle.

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

Skip Silence is one script (`scripts/skipsilence.lua`) with two detectors. Only one mode is active at a time, selected from `G` → Skip silence; `F11` toggles Off and the last active mode.

| Mode | Detection | Best for |
| :--- | :--- | :--- |
| Audio | FFmpeg `silencedetect` audio filter with the existing threshold, ramp, and speed options. | Noisy audio or videos without text subtitles. |
| Subtitles | Gaps between text subtitle cues from `sub-lines`, with a speed ramp and a lead-out before the next cue. | Clean text captions; skips gaps that contain only music or ambient audio. |
| Off | No skipping. | Original playback. |

Subtitle mode only skips when the next cue is known and the gap meets `sub_min_gap`; it does nothing when subtitles are missing or bitmap-only. Subtitle tuning lives in `script-opts/skipsilence.conf` (`sub_min_gap`, `sub_lead_out`, `sub_startdelay`, `sub_refresh_interval`). Audio threshold bindings and tuning remain unchanged.

### Speed panel and animations

- The right-side speed button opens the standalone Playback speed panel. Back or Enter closes it through `menu(nil)`.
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

- `mpv.conf`: rendering, playback, and script settings.
- `input.conf`: custom keybindings.
- `scripts/`: Lua scripts.
- `script-opts/`: per-script configuration.
- `screenshots/`: README showcase images.

## Credits

- **mpv YouTube Layout** by [Camren584](https://github.com/Camren584/mpv-youtube-layout): YouTube-style controller with built-in seek previews and playlist covers. This setup uses commit `4348133`; newer versions are on the [releases page](https://github.com/Camren584/mpv-youtube-layout/releases/latest).
- **mpv-osc-tethys** by [Zren](https://github.com/Zren/mpv-osc-tethys): upstream project that mpv YouTube Layout is forked from.
- **ModernZ** by [Samillion](https://github.com/Samillion/ModernZ): previous OSC, replaced by mpv YouTube Layout.
- **Thumbfast** by [po5](https://github.com/po5/thumbfast): previous seek-thumbnail script, replaced by the controller's built-in previews.
- Authors of Playlist Manager, Quality Menu, Skip Silence, Better Chapters, Reload, Seek To, Autoload, Night Color, and KWin PiP, plus the [mpv](https://mpv.io) project.
