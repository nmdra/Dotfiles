# 🎬 mpv Configuration Guide

A modernized, high-performance mpv setup featuring **ModernZ**, high-quality rendering, and a curated set of functional scripts.

## 🚀 Highlights

- **Core Engine:** Uses `vo=gpu-next` and `gpu-hq` for superior visual fidelity.
- **OSC Replacement:** [ModernZ](https://github.com/Samillion/ModernZ) provides a sleek, modern UI with hover thumbnails.
- **Hardware Decoding:** Optimized with `hwdec=auto-copy-safe` and silent fallback handling.
- **Audio:** Intelligent dynamic normalization (`dynaudnorm`) enabled by default.

---

## ⌨️ Essential Keybindings

### **Playback & Navigation**
| Key | Action |
| :--- | :--- |
| `SPACE` | Toggle Pause |
| `f` | Toggle Fullscreen |
| `m` | Mute/Unmute |
| `UP` / `DOWN` | Adjust Volume |
| `[` / `]` | Adjust Speed (±0.25) |
| `{` / `}` | Reset Speed to 1.0 |
| `q` | Quit and Save Position |

### **Seeking**
| Key | Interval |
| :--- | :--- |
| `LEFT` / `RIGHT` | 5 Seconds |
| `Ctrl + LEFT/RIGHT` | 10 Seconds |
| `Shift + UP/DOWN` | 30 Seconds |
| `Ctrl + UP/DOWN` | Subtitle Seek (Prev/Next Sub) |

### **UI & Scripts**
| Key | Script / Feature |
| :--- | :--- |
| `v` | **ModernZ:** Cycle UI Visibility |
| `w` | **ModernZ:** Toggle Persistent Progress Bar |
| `x` | **ModernZ:** Temporarily Show OSC |
| `SHIFT + ENTER` / `ENTER` | **Playlist Manager:** Open Visual Playlist |
| `F` / `Ctrl + f` | **Quality Menu:** Change Video Quality (YouTube, etc.) |
| `Alt + f` | **Quality Menu:** Change Audio Quality |
| `F11` | **Skip Silence:** Toggle Auto-Skip Silent Parts |
| `t` | **Seek To:** Input Absolute Timestamp |
| `F5` / `Ctrl + r` | **Reload:** Reload stuck streams |
| `PGUP` / `PGDWN` | **Better Chapters:** Next/Prev Chapter (cross-file) |
| `Ctrl + t` | **PiP / Always on Top:** Toggle Picture-in-Picture (KDE Wayland via `kwin-pip`) |
| `Ctrl + p` | **PiP only:** Dedicated `kwin_pip/toggle` binding (script option `key=`) |

### **Video & Audio Filters**
| Key | Action |
| :--- | :--- |
| `b` | Toggle Debanding |
| `B` | Cycle Deband Strength (Light/Med/Heavy) |
| `F2` | Cycle Audio Normalization (Loudnorm/Dynaudnorm/Off) |
| `Ctrl + Alt + r` | Rotate Video (90/180/270/0) |

---

## 🛠 Active Scripts

1.  **ModernZ:** The primary On-Screen Controller.
2.  **Thumbfast:** Provides hover thumbnails on the seekbar.
3.  **Playlist Manager:** Manage your queue with a visual menu.
4.  **Skip Silence:** Automatically fast-forwards through silence (ideal for lectures/talks).
5.  **Quality Menu:** On-the-fly quality switching for web streams.
6.  **Better Chapters:** Seamless chapter navigation that can jump between files.
7.  **Reload:** Automatically fixes streams that stop buffering.
8.  **Night Color:** Disables KDE Night Light during video playback and restores it on pause/stop.
9.  **Audio Visualizer:** Visualizes audio for music files.
10. **Autoload:** Automatically loads neighboring files into the playlist.
11. **Seek To:** Jump to an absolute timestamp with the `t` key.
12. **KWin PiP (`kwin-pip`):** Picture-in-Picture / always-on-top on KDE Plasma 6 Wayland. It watches mpv's `ontop` property (`Ctrl + t`, `T`, or ModernZ pin) and asks KWin to keep the window above others, show it on all desktops, hide it from the taskbar and Alt+Tab, and shrink it into a screen corner at the video's aspect ratio. While pinned it removes the window border and restores everything on unpin. Also provides `Ctrl + p` / `script-binding kwin_pip/toggle`, script messages `script-message-to kwin_pip on|off|toggle`, and exposes state as `user-data/pip/on`. Shows OSD feedback and errors on failure. Config: `script-opts/kwin-pip.conf`. (On X11, mpv's native `ontop` is used.)

---

## 📁 Directory Structure
- `mpv.conf`: Main performance and player settings.
- `input.conf`: All custom keybindings listed above.
- `scripts/`: Lua scripts for extended functionality.
- `script-opts/`: Individual configuration files for scripts.
- `fonts/`: Icon font required for ModernZ.
