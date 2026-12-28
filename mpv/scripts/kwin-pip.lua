-- kwin-pip.lua: picture-in-picture / always-on-top for mpv on KDE Plasma (Wayland)
-- https://github.com/hanami117/mpv-kwin-pip
--
-- Wayland gives normal clients no way to keep themselves above other windows, so
-- mpv's `ontop` option does nothing there. This script watches `ontop` and has
-- KWin do the work instead, through a small KWin script loaded over DBus:
--
--   pin    float the window, keep it above, show it on all desktops and shrink it
--          into a screen corner at the video's aspect ratio
--   unpin  put back the previous size and position, drop keep-above and move the
--          window to the current desktop
--
-- Toggle it like any other ontop: the `T` key, `cycle ontop`, or the pin button of
-- OSCs such as ModernZ. It can also be controlled directly:
--   script-binding kwin_pip/toggle   (default key Ctrl+p; `key=` in config)
--   script-message-to kwin_pip on|off|toggle
-- State is exposed as user-data/pip/on. Options: script-opts/kwin-pip.conf.
-- MIT licensed.

local mp = require "mp"
local msg = require "mp.msg"
local utils = require "mp.utils"
local options = require "mp.options"

local o = {
    size = 0.3,               -- PiP box edge, as a fraction of the screen's long side
    max_fraction = 0.4,       -- but never more than this much of the screen's width/height
    margin = 24,              -- gap to the screen edges, in pixels
    corner = "bottom-right",  -- top-left, top-right, bottom-left, bottom-right
    all_desktops = true,      -- follow virtual desktop switches while pinned
    keepaspect = true,        -- keep the video aspect when resizing the pinned window
    key = "Ctrl+p",           -- dedicated toggle binding; empty disables it
    show_messages = true,     -- OSD feedback for toggling and errors
    hide_border = true,       -- remove window border while pinned, restore on unpin
    skip_taskbar = true,      -- hide pinned window from the taskbar
    skip_switcher = true,     -- hide pinned window from Alt+Tab / window switcher
}
options.read_options(o, "kwin-pip")

local corners = {
    ["top-left"] = true, ["top-right"] = true,
    ["bottom-left"] = true, ["bottom-right"] = true,
}
if not corners[o.corner] then
    msg.warn("kwin-pip: invalid corner '" .. tostring(o.corner) .. "', using bottom-right")
    o.corner = "bottom-right"
end

local desktop = (os.getenv("XDG_CURRENT_DESKTOP") or ""):upper()
if not os.getenv("WAYLAND_DISPLAY") or not desktop:find("KDE", 1, true) then
    msg.verbose("not a KDE Wayland session, leaving ontop to mpv")
    return
end

-- Runs inside KWin; `P` (parameters) is prepended as a JSON object.
--
-- The pin script stays loaded while the window is pinned and keeps the old
-- geometry. The unpin script drops keep-above, which is the pin script's cue to
-- put that geometry back and unload itself. skipPager is what tiling scripts such
-- as Krohnkite (with floatSkipPagerWindows) use to float the window and to tile it
-- again afterwards, so it is cleared last.
local KWIN_JS = [[
(function () {
    function unloadSelf() {
        callDBus("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "unloadScript", P.name);
    }

    let w = null;
    for (const c of workspace.windowList()) {
        if (c.pid === P.pid && c.normalWindow && !c.deleted) { w = c; break; }
    }
    if (!w) {
        print("kwin-pip: no window for pid " + P.pid);
        if (P.on) unloadSelf();
        return;
    }

    if (!P.on) {
        w.keepAbove = false;
        if (P.allDesktops) w.onAllDesktops = false;  // lands on the current desktop
        w.skipPager = false;
        w.skipTaskbar = false;
        w.skipSwitcher = false;
        return;
    }

    if (w.fullScreen) w.fullScreen = false;
    w.setMaximize(false, false);
    const g = w.frameGeometry;
    const before = { x: g.x, y: g.y, width: g.width, height: g.height };

    w.skipPager = true;
    w.skipTaskbar = P.skipTaskbar;
    w.skipSwitcher = P.skipSwitcher;
    w.keepBelow = false;
    w.keepAbove = true;
    if (P.allDesktops) w.onAllDesktops = true;

    const a = workspace.clientArea(2 /* MaximizeArea */, w.output, workspace.currentDesktop);
    const longSide = Math.max(a.width, a.height);
    const boxW = Math.min(longSide * P.size, a.width * P.maxFraction);
    const boxH = Math.min(longSide * P.size, a.height * P.maxFraction);
    let width = boxW, height = boxW / P.aspect;
    if (height > boxH) { height = boxH; width = boxH * P.aspect; }
    width = Math.round(width);
    height = Math.round(height);
    const right = P.corner.indexOf("right") !== -1;
    const bottom = P.corner.indexOf("bottom") !== -1;
    w.frameGeometry = {
        x: Math.round(right ? a.x + a.width - width - P.margin : a.x + P.margin),
        y: Math.round(bottom ? a.y + a.height - height - P.margin : a.y + P.margin),
        width: width,
        height: height,
    };

    let finished = false;
    function finish(restore) {
        if (finished) return;
        finished = true;
        w.keepAboveChanged.disconnect(onKeepAbove);
        w.fullScreenChanged.disconnect(onFullScreen);
        workspace.windowRemoved.disconnect(onRemoved);
        if (!w.deleted) {
            w.skipPager = false;
            w.skipTaskbar = false;
            w.skipSwitcher = false;
            if (P.allDesktops) w.onAllDesktops = false;
            if (restore && !w.fullScreen) w.frameGeometry = before;
        }
        unloadSelf();
    }
    function onKeepAbove() {
        // fullscreen can drop keep-above too (tilers do); that is not an unpin
        if (!w.keepAbove && !w.fullScreen) finish(true);
    }
    function onFullScreen() {
        if (w.fullScreen) return;
        if (w.skipPager) w.keepAbove = true;  // back from fullscreen, still pinned
        else finish(false);                   // unpinned while fullscreen
    }
    function onRemoved(c) {
        if (c === w) finish(false);
    }
    w.keepAboveChanged.connect(onKeepAbove);
    w.fullScreenChanged.connect(onFullScreen);
    workspace.windowRemoved.connect(onRemoved);
})();
]]

-- $1 file, $2 script name, $3 "keep" (pin script unloads itself) or "unload".
-- KWin reads the file asynchronously, so cleanup waits a moment, in the
-- background so that mpv quitting does not cut it short.
local RUNNER = [[
for q in qdbus6 qdbus-qt6 qdbus; do command -v "$q" >/dev/null 2>&1 && break; q=; done
[ -n "$q" ] || { echo "kwin-pip: qdbus6/qdbus not found" >&2; rm -f "$1"; exit 1; }
id=$("$q" org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$1" "$2")
[ "$id" -ge 0 ] 2>/dev/null || { echo "kwin-pip: loadScript failed: $id" >&2; rm -f "$1"; exit 1; }
"$q" org.kde.KWin "/Scripting/Script$id" org.kde.kwin.Script.run || exit 1
( sleep 2
  [ "$3" = unload ] && "$q" org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript "$2"
  rm -f "$1" ) </dev/null >/dev/null 2>&1 &
]]

local pid = utils.getpid()
local runs = 0
local applied = false  -- state KWin was last told about
local busy = false
local saved = nil      -- mpv options changed while pinned, restored on unpin

local function is_wayland()
    local ctx = mp.get_property("current-gpu-context", "")
    local vo = mp.get_property("current-vo", "")
    return ctx:find("wayland", 1, true) or vo:find("wayland", 1, true) or vo == "wlshm"
end

local function video_aspect()
    local p = mp.get_property_native("video-out-params")
    if p and (p.dw or 0) > 0 and (p.dh or 0) > 0 then
        local w, h = p.dw, p.dh
        if (p.rotate or 0) % 180 == 90 then w, h = h, w end
        return w / h
    end
    return 16 / 9
end

local function kwin_run(params, done)
    runs = runs + 1
    local name = string.format("mpv-kwin-pip-%d-%d", pid, runs)
    params.name = name
    local path = utils.join_path(os.getenv("XDG_RUNTIME_DIR") or "/tmp", name .. ".js")
    local f, err = io.open(path, "w")
    if not f then
        msg.error("cannot write " .. path .. ": " .. tostring(err))
        return done(false)
    end
    f:write("const P = ", utils.format_json(params), ";\n", KWIN_JS)
    f:close()
    mp.command_native_async({
        name = "subprocess",
        args = { "sh", "-c", RUNNER, "kwin-pip", path, name, params.on and "keep" or "unload" },
        playback_only = false,
        capture_stdout = true,
        capture_stderr = true,
    }, function(_, res)
        local ok = res and res.status == 0
        if not ok then
            msg.error("KWin call failed: " .. tostring(res and (res.stderr or res.error_string)))
        end
        done(ok)
    end)
end

local sync

local function notify(text, duration)
    if not o.show_messages then return end
    if mp.get_property_native("user-data/youtube_layout/ready") == true then
        mp.commandv("script-message-to", "mpv_youtube_layout", "osc-message", text)
    else
        mp.osd_message(text, duration or 1.5)
    end
end

local function publish_state(active)
    mp.set_property_native("user-data/pip/on", active)
end
publish_state(false)

local function apply(on)
    busy = true
    if on then
        if mp.get_property_bool("fullscreen") then mp.set_property_bool("fullscreen", false) end
        -- keep mpv from resizing the pinned window to the next file's size
        saved = {
            ["auto-window-resize"] = mp.get_property("auto-window-resize"),
            ["keepaspect-window"] = mp.get_property("keepaspect-window"),
        }
        mp.set_property("auto-window-resize", "no")
        if o.hide_border then
            saved.border = mp.get_property("border")
            mp.set_property_bool("border", false)
        end
    elseif saved then
        -- restore first: keepaspect-window=yes would fight a tiler's layout
        for k, v in pairs(saved) do
            if k ~= "border" then mp.set_property(k, v) end
        end
    end
    kwin_run({
        pid = pid,
        on = on,
        aspect = video_aspect(),
        size = o.size,
        maxFraction = o.max_fraction,
        margin = o.margin,
        corner = o.corner,
        allDesktops = o.all_desktops,
        skipTaskbar = o.skip_taskbar,
        skipSwitcher = o.skip_switcher,
    }, function(ok)
        applied = on
        if ok then
            publish_state(on)
        else
            notify("PiP: action failed (see log)", 3)
        end
        if not on and saved then
            -- wait for KWin to restore the old geometry before bringing the border back
            if saved.border ~= nil then mp.set_property("border", saved.border) end
            saved = nil
        end
        mp.add_timeout(0.25, function()
            if ok and on and o.keepaspect and saved then
                mp.set_property("keepaspect-window", "yes")
            end
            busy = false
            sync()  -- catch toggles that happened meanwhile
        end)
    end)
end

sync = function()
    if busy then return end
    local want = mp.get_property_bool("ontop", false)
    if want == applied then return end
    if not mp.get_property_bool("vo-configured", false) then return end  -- no window yet
    if not is_wayland() then return end
    apply(want)
end

local last_ontop = nil
local function on_ontop(_, value)
    local v = value == true
    if last_ontop ~= nil and v ~= last_ontop then
        if is_wayland() then
            notify(v and "PiP: on" or "PiP: off")
        else
            notify(v and "Keep on top: on" or "Keep on top: off")
        end
    end
    last_ontop = v
    sync()
end

local function toggle()
    mp.set_property_bool("ontop", not mp.get_property_bool("ontop", false))
end

local function set_pip(on)
    if mp.get_property_bool("ontop", false) == on then
        sync()  -- already in that state; retry if a previous KWin call failed
    else
        mp.set_property_bool("ontop", on)
    end
end

mp.register_script_message("on", function() set_pip(true) end)
mp.register_script_message("off", function() set_pip(false) end)
mp.register_script_message("toggle", toggle)
if o.key and o.key ~= "" then
    mp.add_key_binding(o.key, "toggle", toggle)
end

mp.observe_property("ontop", "bool", on_ontop)
mp.observe_property("vo-configured", "bool", sync)
