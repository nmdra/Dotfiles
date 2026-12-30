-- credits: https://gist.github.com/Zharkan/5f65ff9b1da85b2a2c79b777ed9e6199
--
-- Disables KDE Night Light during video playback and restores it while
-- paused or when playback stops. Audio-only files leave Night Light untouched.

local night_color_script_disabled = false
local qdbus_cmd = nil
local pending_restore = nil

local function is_scrubbing()
    return mp.get_property_native("user-data/youtube_layout/scrubbing") == true
end

local function cancel_pending_restore()
    if pending_restore then
        pending_restore:kill()
        pending_restore = nil
    end
end

local function run_command(args)
    local result = mp.command_native({
        name = "subprocess",
        args = args,
        capture_stdout = true,
        capture_stderr = true,
        playback_only = false,
    })
    if not result or result.status ~= 0 then
        return nil
    end
    return (result.stdout or ""):match("^%s*(.-)%s*$")
end

local function find_qdbus()
    if qdbus_cmd then
        return qdbus_cmd
    end
    for _, candidate in ipairs({ "qdbus6", "qdbus" }) do
        if run_command({ candidate, "--help" }) ~= nil then
            qdbus_cmd = candidate
            return qdbus_cmd
        end
    end
    return nil
end

local function is_night_color_enabled()
    local cmd = find_qdbus()
    if not cmd then
        return false
    end
    local state = run_command({
        cmd,
        "org.kde.KWin",
        "/org/kde/KWin/NightLight",
        "org.kde.KWin.NightLight.running",
    })
    return state == "true"
end

local function toggle_night_color()
    local cmd = find_qdbus()
    if not cmd then
        mp.msg.warn("night-color: neither qdbus6 nor qdbus is available")
        return false
    end
    local result = run_command({
        cmd,
        "org.kde.kglobalaccel",
        "/component/kwin",
        "org.kde.kglobalaccel.Component.invokeShortcut",
        "Toggle Night Color",
    })
    return result ~= nil
end

local function notify(text)
    if mp.get_property_native("user-data/youtube_layout/ready") == true then
        mp.commandv("script-message-to", "mpv_youtube_layout", "osc-message", text)
    else
        mp.osd_message(text)
    end
end

local function is_audio_file()
    local track_list = mp.get_property_native("track-list")
    if not track_list then
        return true
    end
    for _, track in ipairs(track_list) do
        if track.type == "video" and not track.albumart then
            return false
        end
    end
    return true
end

local function restore_night_color()
    cancel_pending_restore()
    if not night_color_script_disabled then
        return
    end
    if is_night_color_enabled() then
        night_color_script_disabled = false
        return
    end
    if toggle_night_color() then
        night_color_script_disabled = false
        notify("Night color restored")
    end
end

local function disable_night_color_for_video()
    if is_audio_file() or night_color_script_disabled then
        return
    end
    if is_night_color_enabled() and toggle_night_color() then
        night_color_script_disabled = true
        notify("Night color disabled for video playback")
    end
end

local function handle_file_loaded()
    if is_audio_file() then
        restore_night_color()
        return
    end
    -- mpv.conf starts playback paused; wait until playback resumes.
    if not mp.get_property_bool("pause") then
        disable_night_color_for_video()
    end
end

local function handle_pause_change(_, is_paused)
    if is_paused then
        -- The controller briefly pauses playback while dragging the seekbar.
        -- Wait so a click or short scrub does not toggle Night Light.
        cancel_pending_restore()
        pending_restore = mp.add_timeout(0.25, function()
            pending_restore = nil
            if is_scrubbing() or not mp.get_property_bool("pause", false) then
                return
            end
            restore_night_color()
        end)
    else
        cancel_pending_restore()
        if not is_audio_file() then
            disable_night_color_for_video()
        end
    end
end

mp.register_event("file-loaded", handle_file_loaded)
mp.observe_property("pause", "bool", handle_pause_change)
mp.register_event("end-file", restore_night_color)
mp.register_event("close-window", restore_night_color)
