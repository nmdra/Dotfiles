-- kwin-pip.lua: picture-in-picture / always-on-top for mpv on KDE Plasma (Wayland)
-- https://github.com/hanami117/mpv-kwin-pip
--
-- Wayland gives normal clients no way to keep themselves above other windows, so
-- mpv's `ontop` option does nothing there. This script watches `ontop` and has
-- KWin do the work instead, through KWin scripts loaded over DBus:
--
--   pin    float the window, keep it above, show it on all desktops and shrink it
--          into a screen corner at the video's aspect ratio
--   unpin  put back the previous size, position, maximize/fullscreen state and
--          window flags, drop keep-above and move the window to the current desktop
--
-- Toggle it like any other ontop: the `T` key, `cycle ontop`, the Miniplayer
-- button of the controller, or directly:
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
    restore_desktop = false,  -- unpin on the original virtual desktop instead of current
}
options.read_options(o, "kwin-pip")

local function clamp_number(v, lo, hi, fallback)
    v = tonumber(v)
    if not v then return fallback end
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

o.size = clamp_number(o.size, 0.05, 0.9, 0.3)
o.max_fraction = clamp_number(o.max_fraction, 0.05, 1.0, 0.4)
o.margin = math.floor(clamp_number(o.margin, 0, 1000, 24))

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

local runtime = os.getenv("XDG_RUNTIME_DIR") or "/tmp"
local pid = utils.getpid()
local runs = 0

-- Runs inside KWin; `P` (parameters) is prepended as a JSON object.
-- The pin script stays loaded while the window is pinned, saves the original
-- window state, and restores it if keep-above is cleared externally. Results and
-- events go back to Lua through a tiny per-process D-Bus listener.
local KWIN_JS = [==[
(function () {
    function ack(payload) {
        payload.name = P.name;
        payload.token = P.token;
        if (P.ackName) {
            try {
                callDBus(P.ackName, "/org/mpv/KWinPip", "org.mpv.KWinPip", "Ack", JSON.stringify(payload));
            } catch (e) {}
        }
    }
    function unloadSelf() {
        try { callDBus("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "unloadScript", P.name); } catch (e) {}
    }
    function rect(g) {
        return { x: Math.round(g.x), y: Math.round(g.y), width: Math.round(g.width), height: Math.round(g.height) };
    }
    function findWindow() {
        const list = workspace.windowList().filter(c => c && !c.deleted && c.normalWindow);
        let w = null;
        for (const c of list) {
            if (c.pid === P.pid) { w = c; break; }
        }
        if (!w) {
            const mpvs = list.filter(c => String(c.resourceClass || "").toLowerCase().indexOf("mpv") !== -1);
            w = mpvs.find(c => c.active) || mpvs[0] || null;
        }
        return w;
    }
    function clientAreaFor(w) {
        let out = w.output;
        if (!out && workspace.activeScreen) out = workspace.activeScreen;
        if (!out && workspace.activeOutput) out = workspace.activeOutput;
        let area = null;
        try { area = workspace.clientArea(2 /* MaximizeArea */, out, workspace.currentDesktop); } catch (e) {}
        if (!area || !(area.width > 0) || !(area.height > 0)) {
            try { area = workspace.clientArea(4 /* WorkArea */, out, workspace.currentDesktop); } catch (e) {}
        }
        return area || null;
    }
    function placePinned(w) {
        const a = clientAreaFor(w);
        if (!a) return false;
        const longSide = Math.max(a.width, a.height);
        const boxW = Math.min(longSide * P.size, a.width * P.maxFraction);
        const boxH = Math.min(longSide * P.size, a.height * P.maxFraction);
        let width = boxW, height = boxW / P.aspect;
        if (height > boxH) { height = boxH; width = boxH * P.aspect; }
        width = Math.max(1, Math.round(width));
        height = Math.max(1, Math.round(height));
        const right = String(P.corner).indexOf("right") !== -1;
        const bottom = String(P.corner).indexOf("bottom") !== -1;
        w.frameGeometry = {
            x: Math.round(right ? a.x + a.width - width - P.margin : a.x + P.margin),
            y: Math.round(bottom ? a.y + a.height - height - P.margin : a.y + P.margin),
            width: width,
            height: height,
        };
        return true;
    }
    function restoreDesktops(w, orig) {
        if (!orig) return;
        try {
            if (orig.onAllDesktops) {
                w.onAllDesktops = true;
            } else {
                w.onAllDesktops = false;
                if (P.restoreDesktop && orig.desktopIds && orig.desktopIds.length && workspace.desktops) {
                    const wanted = orig.desktopIds;
                    const targets = [];
                    for (const d of workspace.desktops) {
                        if (wanted.indexOf(d.id) !== -1) targets.push(d);
                    }
                    if (targets.length) w.desktops = targets;
                }
            }
        } catch (e) {}
    }
    function restoreWindow(w, orig) {
        if (!orig) {
            w.keepAbove = false;
            if (P.allDesktops) w.onAllDesktops = false;
            w.skipPager = false;
            w.skipTaskbar = false;
            w.skipSwitcher = false;
            return;
        }
        restoreDesktops(w, orig);
        w.noBorder = !!orig.noBorder;
        w.skipTaskbar = !!orig.skipTaskbar;
        w.skipPager = !!orig.skipPager;
        w.skipSwitcher = !!orig.skipSwitcher;
        w.keepBelow = !!orig.keepBelow;
        w.keepAbove = !!orig.keepAbove;
        if (orig.geometry) w.frameGeometry = orig.geometry;
        const mode = Number(orig.maximizeMode) || 0;
        if (mode) {
            const vertically = (mode & 1) !== 0;
            const horizontally = (mode & 2) !== 0;
            try { w.setMaximize(vertically, horizontally, orig.geometry); }
            catch (e) { try { w.setMaximize(vertically, horizontally); } catch (e2) {} }
        }
        if (orig.fullScreen) w.fullScreen = true;
    }
    try {
        const w = findWindow();
        if (!w) {
            ack({ ok: false, error: "no window for pid " + P.pid });
            if (P.mode === "pin") unloadSelf();
            return;
        }
        if (P.mode === "unpin") {
            try {
                restoreWindow(w, P.original);
                ack({ ok: true, kind: "unpin" });
            } catch (e) {
                ack({ ok: false, error: String(e) });
            }
            unloadSelf();
            return;
        }

        let orig = P.original || null;
        if (!orig) {
            orig = {
                fullScreen: !!w.fullScreen,
                maximizeMode: Number(w.maximizeMode) || 0,
                noBorder: !!w.noBorder,
                skipTaskbar: !!w.skipTaskbar,
                skipPager: !!w.skipPager,
                skipSwitcher: !!w.skipSwitcher,
                keepAbove: !!w.keepAbove,
                keepBelow: !!w.keepBelow,
                onAllDesktops: !!w.onAllDesktops,
                desktopIds: (w.desktops || []).map(function (d) { return d.id; }),
                geometry: null,
            };
            if (w.fullScreen) w.fullScreen = false;
            if (orig.maximizeMode) w.setMaximize(false, false);
            orig.geometry = rect(w.frameGeometry);
        }

        let finished = false;
        function disconnect() {
            try { w.keepAboveChanged.disconnect(onKeepAbove); } catch (e) {}
            try { w.fullScreenChanged.disconnect(onFullScreen); } catch (e) {}
            try { w.outputChanged.disconnect(onLayout); } catch (e) {}
            try { workspace.windowRemoved.disconnect(onRemoved); } catch (e) {}
            try { if (workspace.screensChanged) workspace.screensChanged.disconnect(onLayout); } catch (e) {}
            try { if (workspace.screenOrderChanged) workspace.screenOrderChanged.disconnect(onLayout); } catch (e) {}
            try { if (workspace.currentDesktopChanged) workspace.currentDesktopChanged.disconnect(onLayout); } catch (e) {}
        }
        function restoreAndFinish(event) {
            if (finished) return;
            finished = true;
            disconnect();
            if (!w.deleted) {
                try { restoreWindow(w, orig); } catch (e) {}
            }
            if (event) ack({ ok: true, kind: "event", event: event });
            unloadSelf();
        }
        function onKeepAbove() {
            if (finished) return;
            if (!w.keepAbove && !w.fullScreen) restoreAndFinish("external_unpin");
        }
        function onFullScreen() {
            if (finished) return;
            if (w.fullScreen) return;
            if (!w.keepAbove) w.keepAbove = true;
            applyPinned();
        }
        function onLayout() {
            if (finished || w.deleted || w.fullScreen) return;
            if (w.keepAbove) placePinned(w);
        }
        function onRemoved(c) {
            if (c !== w || finished) return;
            finished = true;
            disconnect();
            ack({ ok: true, kind: "event", event: "window_removed" });
            unloadSelf();
        }
        function applyPinned() {
            if (finished || w.deleted) return;
            w.skipPager = true;
            w.skipTaskbar = !!P.skipTaskbar;
            w.skipSwitcher = !!P.skipSwitcher;
            w.keepBelow = false;
            if (P.allDesktops) w.onAllDesktops = true;
            if (P.hideBorder) w.noBorder = true;
            w.keepAbove = true;
            placePinned(w);
        }

        applyPinned();
        w.keepAboveChanged.connect(onKeepAbove);
        w.fullScreenChanged.connect(onFullScreen);
        try { w.outputChanged.connect(onLayout); } catch (e) {}
        workspace.windowRemoved.connect(onRemoved);
        try { if (workspace.screensChanged) workspace.screensChanged.connect(onLayout); } catch (e) {}
        try { if (workspace.screenOrderChanged) workspace.screenOrderChanged.connect(onLayout); } catch (e) {}
        try { if (workspace.currentDesktopChanged) workspace.currentDesktopChanged.connect(onLayout); } catch (e) {}
        ack({ ok: true, kind: "pin", original: orig });
    } catch (e) {
        ack({ ok: false, error: String(e) });
        if (P.mode === "pin") unloadSelf();
    }
})();
]==]

local PY_HELPER = [==[
import sys, os
from gi.repository import Gio, GLib

name, result_path, ready_path, parent_pid = sys.argv[1:5]
node_xml = """<node>
<interface name="org.mpv.KWinPip">
  <method name="Ack"><arg type="s" name="payload" direction="in"/></method>
</interface>
</node>"""
node = Gio.DBusNodeInfo.new_for_xml(node_xml)
iface = node.lookup_interface("org.mpv.KWinPip")
loop = GLib.MainLoop()

def on_call(conn, sender, path, iface_name, method, params, invocation):
    if method == "Ack":
        (payload,) = params.unpack()
        try:
            with open(result_path, "a", encoding="utf-8") as f:
                f.write(str(payload).replace("\n", " ") + "\n")
                f.flush()
        except Exception:
            pass
        invocation.return_value(None)
    else:
        invocation.return_error_literal(Gio.DBusError, Gio.DBusError.UNKNOWN_METHOD, method)

def on_bus(conn, n):
    conn.register_object("/org/mpv/KWinPip", iface, on_call, None, None)

def on_name(conn, n):
    with open(ready_path, "w") as f:
        f.write("ready\n")

def on_lost(conn, n):
    try:
        os.remove(ready_path)
    except OSError:
        pass
    loop.quit()

def check_parent():
    if not os.path.exists("/proc/%s" % parent_pid):
        loop.quit()
        return False
    return True

Gio.bus_own_name(Gio.BusType.SESSION, name, Gio.BusNameOwnerFlags.DO_NOT_QUEUE,
                 on_bus, on_name, on_lost)
GLib.timeout_add_seconds(1, check_parent)
loop.run()
]==]

local ack_name = string.format("org.mpv.KWinPip.p%d", pid)
local ack_file = utils.join_path(runtime, string.format("mpv-kwin-pip-ack-%d.jsonl", pid))
local ready_file = utils.join_path(runtime, string.format("mpv-kwin-pip-ack-%d.ready", pid))
local helper_py = utils.join_path(runtime, string.format("mpv-kwin-pip-ack-%d.py", pid))
local helper_err = utils.join_path(runtime, string.format("mpv-kwin-pip-ack-%d.err", pid))

local ack_ready = false
local ack_failed = false
local ack_waiters = nil
local ack_seen = 0
local pending = {}
local fast_timer = nil
local event_timer = nil
local qdbus_bin = nil

local applied = false
local busy = false
local saved = nil
local pin_state = nil       -- { name, original, key }
local last_ontop = nil
local refresh_timer = nil

local notify, publish_state, restore_saved_mpv, handle_event, is_wayland
local poll_acks, update_poll, kwin_run, kick, apply_action, refresh_pin

local function find_exe(name)
    if name:find("/", 1, true) then
        local st = utils.file_info and utils.file_info(name)
        return st and st.is_file and name or nil
    end
    local path = os.getenv("PATH") or ""
    for dir in path:gmatch("[^:]+") do
        local p = utils.join_path(dir, name)
        local st = utils.file_info and utils.file_info(p)
        if st and st.is_file then return p end
    end
    return nil
end

local function find_qdbus()
    if qdbus_bin then return qdbus_bin end
    for _, name in ipairs({ "qdbus6", "qdbus-qt6", "qdbus" }) do
        local p = find_exe(name)
        if p then qdbus_bin = p; return p end
    end
    return nil
end

local python_bin = find_exe("python3")

local function write_file(path, content)
    local f, err = io.open(path, "w")
    if not f then return false, err end
    f:write(content)
    f:close()
    return true
end

local function read_flag(path)
    local f = io.open(path, "r")
    if not f then return false end
    f:close()
    return true
end

local function restore_saved_mpv_impl(restore_fullscreen)
    if not saved then return end
    local s = saved
    saved = nil
    if s["auto-window-resize"] ~= nil then
        mp.set_property("auto-window-resize", s["auto-window-resize"])
    end
    if s["keepaspect-window"] ~= nil then
        mp.set_property("keepaspect-window", s["keepaspect-window"])
    end
    if restore_fullscreen and s.was_fullscreen then
        mp.set_property_bool("fullscreen", true)
    end
end
restore_saved_mpv = restore_saved_mpv_impl

notify = function(text, duration)
    if not o.show_messages then return end
    if mp.get_property_native("user-data/youtube_layout/ready") == true then
        mp.commandv("script-message-to", "mpv_youtube_layout", "osc-message", text)
    else
        mp.osd_message(text, duration or 1.5)
    end
end

publish_state = function(active)
    mp.set_property_native("user-data/pip/on", active)
end
publish_state(false)

local function video_aspect()
    local p = mp.get_property_native("video-out-params")
    if p and (p.dw or 0) > 0 and (p.dh or 0) > 0 then
        local w, h = p.dw, p.dh
        if (p.rotate or 0) % 180 == 90 then w, h = h, w end
        return w / h
    end
    return 16 / 9
end

local function desired_params()
    return {
        aspect = video_aspect(),
        size = o.size,
        maxFraction = o.max_fraction,
        margin = o.margin,
        corner = o.corner,
        allDesktops = o.all_desktops,
        skipTaskbar = o.skip_taskbar,
        skipSwitcher = o.skip_switcher,
        hideBorder = o.hide_border,
        restoreDesktop = o.restore_desktop,
    }
end

local function geom_key(p)
    return string.format("%.6f|%.4f|%.4f|%d|%s|%s|%s|%s|%s|%s",
        p.aspect, p.size, p.maxFraction, p.margin, p.corner,
        tostring(p.allDesktops), tostring(p.skipTaskbar),
        tostring(p.skipSwitcher), tostring(p.hideBorder), tostring(p.restoreDesktop))
end

handle_event = function(obj)
    if obj.kind ~= "event" then return end
    if not pin_state or obj.name ~= pin_state.name then return end
    local event = obj.event
    if event ~= "external_unpin" and event ~= "window_removed" then return end
    pin_state = nil
    applied = false
    if event_timer then event_timer:pause() end
    restore_saved_mpv(false)
    publish_state(false)
    if mp.get_property_bool("ontop", false) then
        last_ontop = false
        mp.set_property_bool("ontop", false)
    end
    if event == "external_unpin" then notify("PiP: off") end
end

local function handle_ack(obj)
    local token = obj.token
    if token and pending[token] then
        local cb = pending[token]
        pending[token] = nil
        update_poll()
        cb(obj)
    end
    if obj.kind == "event" then handle_event(obj) end
end

poll_acks = function()
    if not ack_ready then return end
    local f = io.open(ack_file, "r")
    if not f then return end
    local all = f:read("*a") or ""
    f:close()
    local idx = 0
    for line in all:gmatch("([^\n]*)\n") do
        idx = idx + 1
        if idx > ack_seen then
            ack_seen = idx
            if line ~= "" then
                local ok, obj = pcall(utils.parse_json, line)
                if ok and type(obj) == "table" then handle_ack(obj) end
            end
        end
    end
end

update_poll = function()
    local has_pending = next(pending) ~= nil
    if has_pending and not fast_timer then
        fast_timer = mp.add_periodic_timer(0.02, function() poll_acks() end)
    elseif not has_pending and fast_timer then
        fast_timer:kill()
        fast_timer = nil
    end
end

local function call_ack_waiters(result)
    local ws = ack_waiters
    ack_waiters = nil
    if ws then
        for _, cb in ipairs(ws) do cb(result) end
    end
end

local function ensure_ack(cb)
    if ack_ready then cb(true); return end
    if ack_failed then cb(false); return end
    if ack_waiters then
        ack_waiters[#ack_waiters + 1] = cb
        return
    end
    ack_waiters = { cb }
    if not python_bin then
        ack_failed = true
        call_ack_waiters(false)
        return
    end
    local ok, werr = write_file(helper_py, PY_HELPER)
    if not ok then
        msg.error("kwin-pip: cannot write ack helper: " .. tostring(werr))
        ack_failed = true
        call_ack_waiters(false)
        return
    end
    os.remove(ack_file)
    os.remove(ready_file)
    os.remove(helper_err)
    mp.command_native_async({
        name = "subprocess",
        args = {
            "sh", "-c",
            '"$1" "$2" "$3" "$4" "$5" "$6" </dev/null >>"$7" 2>&1 &',
            "kwin-pip-ack", python_bin, helper_py, ack_name, ack_file, ready_file, tostring(pid), helper_err,
        },
        playback_only = false,
    }, function() end)
    local tries = 0
    local function wait_ready()
        tries = tries + 1
        if read_flag(ready_file) then
            ack_ready = true
            poll_acks()
            call_ack_waiters(true)
        elseif tries >= 60 then
            ack_failed = true
            local err = ""
            local f = io.open(helper_err, "r")
            if f then err = f:read("*a") or ""; f:close() end
            msg.error("kwin-pip: ack helper failed to start (python3-gi / session D-Bus needed): " .. err)
            call_ack_waiters(false)
        else
            mp.add_timeout(0.05, wait_ready)
        end
    end
    mp.add_timeout(0.02, wait_ready)
end

local function qdbus_call(args, cb)
    local bin = find_qdbus()
    if not bin then
        cb(false, "", "qdbus6/qdbus-qt6/qdbus not found")
        return
    end
    local full = { bin }
    for _, v in ipairs(args) do full[#full + 1] = v end
    mp.command_native_async({
        name = "subprocess",
        args = full,
        playback_only = false,
        capture_stdout = true,
        capture_stderr = true,
    }, function(success, res)
        local ok = success and res and res.status == 0
        local out = (res and res.stdout) or ""
        local err = (res and (res.stderr ~= "" and res.stderr or res.error_string)) or ""
        cb(ok, out, err)
    end)
end

local function unload_script(name, cb)
    if not name or name == "" then
        if cb then cb() end
        return
    end
    qdbus_call({ "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting.unloadScript", name }, function()
        if cb then cb() end
    end)
end

kwin_run = function(params, opts, cb)
    opts = opts or {}
    ensure_ack(function(ackok)
        if not ackok then
            cb({ ok = false, error = "ack helper unavailable" })
            return
        end
        runs = runs + 1
        local name = string.format("mpv-kwin-pip-%d-%d", pid, runs)
        local token = string.format("%d-%d-%d", pid, runs, os.time and os.time() or 0)
        params.name = name
        params.token = token
        params.ackName = ack_name
        params.pid = pid
        local path = utils.join_path(runtime, name .. ".js")
        local ok, werr = write_file(path, "const P = " .. utils.format_json(params) .. ";\n" .. KWIN_JS)
        if not ok then
            cb({ ok = false, error = "cannot write " .. path .. ": " .. tostring(werr) })
            return
        end

        local function fail(msg)
            os.remove(path)
            cb({ ok = false, error = msg })
        end

        local function start_load()
            qdbus_call({ "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting.loadScript", path, name }, function(lok, out, lerr)
                if not lok then
                    fail("loadScript failed: " .. tostring(lerr))
                    return
                end
                local id = tonumber((out or ""):match("-?%d+") or "")
                if not id or id < 0 then
                    fail("loadScript returned " .. tostring(out))
                    return
                end
                local timer
                pending[token] = function(obj)
                    if timer and timer.kill then timer:kill() end
                    os.remove(path)
                    update_poll()
                    cb(obj)
                end
                update_poll()
                timer = mp.add_timeout(2.5, function()
                    if not pending[token] then return end
                    pending[token] = nil
                    update_poll()
                    unload_script(name)
                    os.remove(path)
                    cb({ ok = false, error = "timeout waiting for KWin script" })
                end)
                qdbus_call({ "org.kde.KWin", "/Scripting/Script" .. id, "org.kde.kwin.Script.run" }, function(rok, _, rerr)
                    if not rok and pending[token] then
                        pending[token] = nil
                        update_poll()
                        if timer and timer.kill then timer:kill() end
                        unload_script(name)
                        os.remove(path)
                        cb({ ok = false, error = "run failed: " .. tostring(rerr) })
                    end
                end)
            end)
        end

        if opts.unload then
            unload_script(opts.unload, start_load)
        else
            start_load()
        end
    end)
end

local function revert_ontop()
    if mp.get_property_bool("ontop", false) ~= applied then
        last_ontop = applied
        mp.set_property_bool("ontop", applied)
    end
end

local function start_events()
    if not event_timer then
        event_timer = mp.add_periodic_timer(0.4, function() poll_acks() end)
    end
end

local function stop_events()
    if event_timer then
        event_timer:kill()
        event_timer = nil
    end
end

local function pin_params(p, original)
    local params = desired_params()
    for k, v in pairs(p) do params[k] = v end
    params.mode = "pin"
    params.original = original
    return params
end

apply_action = function(on)
    if busy then return end
    busy = true
    if on then
        if not saved then
            saved = {
                ["auto-window-resize"] = mp.get_property("auto-window-resize"),
                ["keepaspect-window"] = mp.get_property("keepaspect-window"),
                was_fullscreen = mp.get_property_bool("fullscreen", false),
            }
        end
        if saved.was_fullscreen then
            mp.set_property_bool("fullscreen", false)
        end
        mp.set_property("auto-window-resize", "no")
        if o.keepaspect then mp.set_property("keepaspect-window", "yes") end

        local p = desired_params()
        local key = geom_key(p)
        local params = pin_params(p, nil)
        kwin_run(params, {}, function(res)
            if res and res.ok then
                pin_state = {
                    name = res.name or params.name,
                    original = res.original,
                    key = key,
                }
                applied = true
                publish_state(true)
                start_events()
            else
                restore_saved_mpv_impl(true)
                revert_ontop()
                notify("PiP: failed to pin (see log)", 3)
                msg.error("kwin-pip: pin failed: " .. tostring(res and res.error))
            end
            busy = false
            kick()
        end)
    else
        local st = pin_state
        if not st then
            applied = false
            restore_saved_mpv_impl(true)
            publish_state(false)
            busy = false
            kick()
            return
        end
        local params = {
            mode = "unpin",
            original = st.original,
            restoreDesktop = o.restore_desktop,
            allDesktops = o.all_desktops,
        }
        kwin_run(params, { unload = st.name }, function(res)
            if res and res.ok then
                pin_state = nil
                applied = false
                stop_events()
                publish_state(false)
                restore_saved_mpv_impl(true)
            else
                revert_ontop()
                notify("PiP: failed to unpin (see log)", 3)
                msg.error("kwin-pip: unpin failed: " .. tostring(res and res.error))
            end
            busy = false
            kick()
        end)
    end
end

refresh_pin = function()
    if busy or not pin_state or not applied then return end
    local p = desired_params()
    local key = geom_key(p)
    if key == pin_state.key then return end
    busy = true
    local st = pin_state
    local params = pin_params(p, st.original)
    kwin_run(params, { unload = st.name }, function(res)
        pin_state.key = key
        if res and res.ok then
            pin_state.name = res.name or params.name
            if res.original then pin_state.original = res.original end
        else
            pin_state.name = nil
            msg.error("kwin-pip: geometry update failed: " .. tostring(res and res.error))
        end
        busy = false
        kick()
    end)
end

kick = function()
    if busy then return end
    local want = mp.get_property_bool("ontop", false)
    if want ~= applied then
        if not mp.get_property_bool("vo-configured", false) then return end
        if not is_wayland() then return end
        apply_action(want)
        return
    end
    if applied and pin_state and is_wayland() then
        refresh_pin()
    end
end

is_wayland = function()
    local ctx = mp.get_property("current-gpu-context", "")
    local vo = mp.get_property("current-vo", "")
    return ctx:find("wayland", 1, true) or vo:find("wayland", 1, true) or vo == "wlshm"
end

local function schedule_refresh()
    if not applied or busy then return end
    if refresh_timer then refresh_timer:kill() end
    refresh_timer = mp.add_timeout(0.15, function()
        refresh_timer = nil
        kick()
    end)
end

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
    kick()
end

local function toggle()
    mp.set_property_bool("ontop", not mp.get_property_bool("ontop", false))
end

local function set_pip(on)
    if mp.get_property_bool("ontop", false) == on then
        kick()
    else
        mp.set_property_bool("ontop", on)
    end
end

if not python_bin then
    msg.warn("kwin-pip: python3 not found; PiP actions will fail")
end

mp.register_script_message("on", function() set_pip(true) end)
mp.register_script_message("off", function() set_pip(false) end)
mp.register_script_message("toggle", toggle)
if o.key and o.key ~= "" then
    mp.add_key_binding(o.key, "toggle", toggle)
end

mp.observe_property("ontop", "bool", on_ontop)
mp.observe_property("vo-configured", "bool", function() kick() end)
mp.observe_property("video-out-params", "native", schedule_refresh)
mp.observe_property("video-rotate", "number", schedule_refresh)

mp.register_event("shutdown", function()
    if fast_timer then fast_timer:kill(); fast_timer = nil end
    if event_timer then event_timer:kill(); event_timer = nil end
    if refresh_timer then refresh_timer:kill(); refresh_timer = nil end
    os.remove(helper_py)
    os.remove(ack_file)
    os.remove(ready_file)
    os.remove(helper_err)
end)
