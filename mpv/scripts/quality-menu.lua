-- quality-menu 4.2.1 - 2025-Jun-29
-- https://github.com/christoph-heinrich/mpv-quality-menu
--
-- Change the stream video and audio quality on the fly.
--
-- Usage:
-- add bindings to input.conf:
-- F     script-binding quality_menu/video_formats_toggle
-- Alt+f script-binding quality_menu/audio_formats_toggle

local mp = require 'mp'
local utils = require 'mp.utils'
local msg = require 'mp.msg'
local assdraw = require 'mp.assdraw'
local opt = require('mp.options')
local script_name = mp.get_script_name()

local opts = {
    --key bindings
    up_binding = 'UP WHEEL_UP',
    down_binding = 'DOWN WHEEL_DOWN',
    select_binding = 'ENTER MBTN_LEFT',
    close_menu_binding = 'ESC MBTN_RIGHT',

    --formatting / cursors
    selected_and_active     = '▶  - ',
    selected_and_inactive   = '●  - ',
    unselected_and_active   = '▷ - ',
    unselected_and_inactive = '○ - ',

    --font size scales by window, if false requires larger font and padding sizes
    scale_playlist_by_window = true,

    --playlist ass style overrides inside curly brackets, \keyvalue is one field, extra \ for escape in lua
    --example {\\fnUbuntu\\fs10\\b0\\bord1} equals: font=Ubuntu, size=10, bold=no, border=1
    --read http://docs.aegisub.org/3.2/ASS_Tags/ for reference of tags
    --undeclared tags will use default osd settings
    --these styles will be used for the whole playlist. More specific styling will need to be hacked in
    --
    --(a monospaced font is recommended but not required)
    style_ass_tags = '{\\fnJetBrains Mono\\fs22\\bord1}',

    -- Shift drawing coordinates. Required for mpv.net compatiblity
    shift_x = 0,
    shift_y = 0,

    --paddings from window edge
    text_padding_x = 24,
    text_padding_y = 20,

    --Screen dim when menu is open
    curtain_opacity = 0.55,

    --how many seconds until the quality menu times out
    --setting this to 0 deactivates the timeout
    menu_timeout = 10,

    --use youtube-dl to fetch a list of available formats (overrides quality_strings)
    fetch_formats = true,

    --hide video formats whose known height is above this limit; 0 disables the cap
    max_height = 1080,

    --list of ytdl-format strings to choose from
    quality_strings_video = [[
    [
    {"1080p" : "bestvideo[height<=?1080]"},
    {"720p" : "bestvideo[height<=?720]"},
    {"480p" : "bestvideo[height<=?480]"},
    {"360p" : "bestvideo[height<=?360]"},
    {"240p" : "bestvideo[height<=?240]"},
    {"144p" : "bestvideo[height<=?144]"}
    ]
    ]],
    quality_strings_audio = [[
    [
    {"default" : "bestaudio/best"}
    ]
    ]],

    --show the video format menu after opening an url
    start_with_menu = false,

    --include unknown formats in the list
    --Unfortunately choosing which formats are video or audio is not always perfect.
    --Set to true to make sure you don't miss any formats, but then the list
    --might also include formats that aren't actually video or audio.
    --Formats that are known to not be video or audio are still filtered out.
    include_unknown = false,

    --hide columns that are identical for all formats
    hide_identical_columns = true,

    --which columns are shown in which order
    --comma separated list, prefix column with "-" to align left
    --
    --columns that might be useful are:
    --resolution, width, height, fps, dynamic_range, tbr, vbr, abr, asr,
    --filesize, filesize_approx, vcodec, acodec, ext, video_ext, audio_ext,
    --language, format, format_note, quality
    --
    --columns that are derived from the above, but with special treatment:
    --size, frame_rate, bitrate_total, bitrate_video, bitrate_audio,
    --codec_video, codec_audio, audio_sample_rate
    --
    --If those still aren't enough or you're just curious, run:
    --yt-dlp -j <url>
    --This outputs unformatted JSON.
    --Format it and look under "formats" to see what's available.
    --
    --Not all videos have all columns available.
    --Be careful, misspelled columns simply won't be displayed, there is no error.
    columns_video = '-resolution,frame_rate,dynamic_range,bitrate_total,size,-codec_video,-codec_audio,format_id',
    columns_audio = 'audio_sample_rate,bitrate_total,size,language,-codec_audio,format_id',

    --columns used for sorting, see "columns_video" for available columns
    --comma separated list, prefix column with "-" to reverse sorting order
    --Leaving this empty keeps the order from yt-dlp/youtube-dl.
    --Be careful, misspelled columns won't result in an error,
    --but they might influence the result.
    sort_video = 'height,fps,tbr,format_id',
    sort_audio = 'asr,tbr,size,format_id',
}
opt.read_options(opts, 'quality-menu')

---@alias Format { properties: {[string]: string}, id: string, label?: string, has_audio?: boolean }
-- auto means yt-dlp chooses the initial capped format; *_active_id == '' means disabled
---@alias Data { video_formats: Format[], audio_formats: Format[], video_active_id?: string, audio_active_id?: string, auto: boolean, video_muxed?: boolean, audio_disabled?: boolean }
---@alias UIState { type: string, type_capitalized: string, name: string , to_other_type: UIState, to_fetching: UIState, to_menu: UIState, is_video: boolean }

do
    ---@param option_string string
    ---@param option_name string
    ---@return Format[]
    local function parse_predefined(option_string, option_name)
        ---@type {[string]: string}[]
        local json, error = utils.parse_json(option_string)
        if error then
            msg.error('Error while parsing JSON of option ' .. option_name .. ': ' .. error)
            return {}
        end
        ---@type Format[]
        local formats = {}
        for i, format in ipairs(json) do
            local label, format_string = next(format)
            formats[i] = {
                properties = {},
                label = label,
                id = format_string,
                has_audio = false,
            }
        end
        return formats
    end

    ---@type Data
    opts.predefined_data = {
        video_formats = parse_predefined(opts.quality_strings_video, 'quality_strings_video'),
        audio_formats = parse_predefined(opts.quality_strings_audio, 'quality_strings_audio'),
        video_active_id = nil,
        audio_active_id = nil,
        auto = true,
        video_muxed = false,
        audio_disabled = false,
    }
end

opts.font_size = tonumber(opts.style_ass_tags:match('\\fs(%d+%.?%d*)')) or mp.get_property_number('osd-font-size') or 25
opts.curtain_opacity = math.max(math.min(opts.curtain_opacity, 1), 0)

---@param input string
---@param separator string
---@return string[]
local function string_split(input, separator)
    if separator == nil then
        separator = '%s'
    end
    local t = {}
    for str in string.gmatch(input, '([^' .. separator .. ']+)') do
        table.insert(t, str)
    end
    return t
end

---@param strings string[]
---@return string[], boolean[]
local function strip_minus(strings)
    local stripped_list = {}
    local had_minus = {}
    for i, val in ipairs(strings) do
        if string.sub(val, 1, 1) == '-' then
            val = string.sub(val, 2)
            had_minus[val] = true
        end
        stripped_list[i] = val
    end
    return stripped_list, had_minus
end

do
    ---@param column_definition string
    ---@return { all: string[], all_align_left: boolean[] }
    local function parse_columns(column_definition)
        local columns, columns_align_left = strip_minus(string_split(column_definition, ','))
        return { all = columns, all_align_left = columns_align_left }
    end

    ---@type { all: string[], all_align_left: boolean[] }
    ---@diagnostic disable-next-line: param-type-mismatch
    opts.columns_video = parse_columns(opts.columns_video)
    ---@type { all: string[], all_align_left: boolean[] }
    ---@diagnostic disable-next-line: param-type-mismatch
    opts.columns_audio = parse_columns(opts.columns_audio)
end

local get_url

-- special thanks to reload.lua (https://github.com/4e6/mpv-reload/)
local pending_resume = nil

local function cancel_pending_resume()
    local pending = pending_resume
    pending_resume = nil
    if not pending then return end
    if pending.seeker then mp.unregister_event(pending.seeker) end
    if pending.timer then pending.timer:kill() end
end

local function reload_resume()
    local reload_duration = mp.get_property_native('duration')
    local time_pos = tonumber(mp.get_property('time-pos'))
    local paused = mp.get_property_bool('pause', false)
    local url = get_url() or mp.get_property('path')
    local seekable = mp.get_property_bool('seekable', true)
    local should_seek = seekable and reload_duration and reload_duration > 0 and time_pos ~= nil

    cancel_pending_resume()
    mp.command('playlist-play-index current')

    if not should_seek and not paused then return end

    -- VOD keeps its position; live streams reload at the live edge. Restore
    -- pause state for both because mpv.conf resets pause on the next file.
    local pending = {
        url = url,
        time = should_seek and time_pos or nil,
        paused = paused,
    }

    local function seeker()
        if pending_resume ~= pending then return end
        cancel_pending_resume()
        if not url or (get_url() or mp.get_property('path')) ~= url then return end
        mp.set_property_bool('pause', pending.paused)
        if pending.time ~= nil then
            mp.commandv('seek', pending.time, 'absolute+exact')
        end
    end

    pending.seeker = seeker
    pending.timer = mp.add_timeout(15, function()
        if pending_resume == pending then cancel_pending_resume() end
    end)
    pending_resume = pending
    mp.register_event('file-loaded', seeker)
end

---@type { video_menu: UIState, audio_menu: UIState, video_fetching: UIState, audio_fetching: UIState }
local states = {
    video_menu = { type = 'video', type_capitalized = 'Video', name = 'video_menu', is_video = true },
    audio_menu = { type = 'audio', type_capitalized = 'Audio', name = 'audio_menu', is_video = false },
    video_fetching = { type = 'video', type_capitalized = 'Video', name = 'video_fetching', is_video = true },
    audio_fetching = { type = 'audio', type_capitalized = 'Audio', name = 'audio_fetching', is_video = false },
}
states.video_menu.to_fetching = states.video_fetching
states.video_menu.to_menu = states.video_menu
states.video_menu.to_other_type = states.audio_menu
states.audio_menu.to_fetching = states.audio_fetching
states.audio_menu.to_menu = states.audio_menu
states.audio_menu.to_other_type = states.video_menu
states.video_fetching.to_fetching = states.video_fetching
states.video_fetching.to_menu = states.video_menu
states.video_fetching.to_other_type = states.audio_fetching
states.audio_fetching.to_fetching = states.audio_fetching
states.audio_fetching.to_menu = states.audio_menu
states.audio_fetching.to_other_type = states.video_fetching

---@type UIState | nil
local open_menu_state = nil
---@type string | nil
local current_url = nil
---@type function | nil
local destructor = nil

local menu_open
local menu_close
local video_formats_toggle
local audio_formats_toggle

local osd = mp.create_osd_overlay('ass-events')
osd.z = 1100

local function hide_osd()
    -- workaround mpv bug, setting to hidden does not cause a redraw
    -- https://github.com/mpv-player/mpv/issues/10227
    osd.data = ''
    osd:update()
    osd.hidden = true
    osd:update()
end

local osd_timer = mp.add_timeout(1, function() menu_close() end)
osd_timer:kill()

---@param message string
---@param time number
local function osd_message(message, time)
    osd.res_x = 1280
    osd.res_y = 720
    osd.hidden = false
    osd.data = message
    osd:update()
    osd_timer.timeout = time
    osd_timer:kill()
    osd_timer:resume()
end

---@alias FormatRaw {format_id: string, vcodec?: string, acodec?: string, filesize: integer?, filesize_approx?: integer, fps?: number, tbr?: number, vbr?: number, abr?: number, asr?: number}

---@param json {formats: FormatRaw[], requested_formats: FormatRaw, requested_downloads: FormatRaw}
---@return Data
local function process_json(json)
    ---@param format FormatRaw
    ---@return boolean
    local function has_video(format)
        return format.vcodec ~= nil and format.vcodec ~= 'none'
    end

    ---@param format FormatRaw
    ---@return boolean
    local function has_audio(format)
        return format.acodec ~= nil and format.acodec ~= 'none'
    end

    ---@param format FormatRaw
    ---@return boolean
    local function is_video(format)
        -- 'none' means it is not a video
        -- nil means it is unknown
        return (opts.include_unknown or format.vcodec) and format.vcodec ~= 'none' or false
    end

    ---@param format FormatRaw
    ---@return boolean
    local function is_audio(format)
        return (opts.include_unknown or format.acodec) and format.acodec ~= 'none' or false
    end

    local max_height = tonumber(opts.max_height) or 0
    ---@param format FormatRaw
    ---@return boolean
    local function height_allowed(format)
        if max_height <= 0 then return true end
        local height = tonumber(format.height)
        if not height and type(format.resolution) == 'string' then
            height = tonumber(format.resolution:match('x(%d+)$'))
        end
        return not height or height <= max_height
    end

    local requested_video = nil
    local requested_audio = nil
    local requested_video_muxed = false
    local requested_formats = json.requested_formats or json.requested_downloads or {}
    for _, format in ipairs(requested_formats) do
        if is_video(format) then
            requested_video = format.format_id
            requested_video_muxed = has_audio(format)
        elseif is_audio(format) then
            requested_audio = format.format_id
        end
    end

    if not requested_video and not requested_audio and type(json.format_id) == 'string' and json.format_id ~= '' then
        if is_video(json) then
            requested_video = json.format_id
            requested_video_muxed = has_audio(json)
        elseif is_audio(json) then
            requested_audio = json.format_id
        end
    end

    local video_formats = {}
    local audio_formats = {}
    local all_formats = {}
    for i = #json.formats, 1, -1 do
        local format = json.formats[i]
        if is_video(format) then
            if height_allowed(format) then
                video_formats[#video_formats + 1] = format
                all_formats[#all_formats + 1] = format
            end
        elseif is_audio(format) then
            audio_formats[#audio_formats + 1] = format
            all_formats[#all_formats + 1] = format
        end
    end

    ---@param format FormatRaw
    local function populate_special_fields(format)
        format.size = format.filesize or format.filesize_approx
        format.frame_rate = format.fps
        format.bitrate_total = format.tbr
        format.bitrate_video = format.vbr
        format.bitrate_audio = format.abr
        format.codec_video = format.vcodec
        format.codec_audio = format.acodec
        format.audio_sample_rate = format.asr
    end

    for _, format in ipairs(all_formats) do
        populate_special_fields(format)
    end

    local sort_video, reverse_video = strip_minus(string_split(opts.sort_video, ','))
    local sort_audio, reverse_audio = strip_minus(string_split(opts.sort_audio, ','))

    ---@param properties string[]
    ---@param reverse {[string]: boolean}
    ---@return fun(a: FormatRaw, b: FormatRaw): boolean
    local function comp(properties, reverse)
        return function(a, b)
            for _, prop in ipairs(properties) do
                local a_val = a[prop]
                local b_val = b[prop]
                if a_val and b_val and type(a_val) ~= 'table' and a_val ~= b_val then
                    if reverse[prop] then
                        return a_val < b_val
                    else
                        return a_val > b_val
                    end
                end
            end
            return false
        end
    end

    if #sort_video > 0 then
        table.sort(video_formats, comp(sort_video, reverse_video))
    end
    if #sort_audio > 0 then
        table.sort(audio_formats, comp(sort_audio, reverse_audio))
    end

    ---@param size integer
    ---@return string
    local function scale_filesize(size)
        if size == nil then
            return ''
        end

        local counter = 0
        while size > 1024 do
            size = size / 1024
            counter = counter + 1
        end

        if counter >= 3 then return string.format('%.1fGiB', size)
        elseif counter >= 2 then return string.format('%.1fMiB', size)
        elseif counter >= 1 then return string.format('%.1fKiB', size)
        else return string.format('%.1fB  ', size)
        end
    end

    ---@param bitrate integer
    ---@return string
    local function scale_bitrate(bitrate)
        if bitrate == nil then
            return ''
        end

        local counter = 0
        while bitrate > 1000 do
            bitrate = bitrate / 1000
            counter = counter + 1
        end

        if counter >= 2 then return string.format('%.1fGbps', bitrate)
        elseif counter >= 1 then return string.format('%.1fMbps', bitrate)
        else return string.format('%.1fKbps', bitrate)
        end
    end

    ---@param format FormatRaw
    local function format_special_fields(format)
        local size_prefix = not format.filesize and format.filesize_approx and '~' or ''
        ---@diagnostic disable-next-line: param-type-mismatch
        format.size = (size_prefix) .. scale_filesize(format.size)
        format.frame_rate = format.fps and format.fps .. 'fps' or ''
        format.bitrate_total = scale_bitrate(format.tbr)
        format.bitrate_video = scale_bitrate(format.vbr)
        format.bitrate_audio = scale_bitrate(format.abr)
        format.codec_video = format.vcodec == nil and 'unknown' or format.vcodec == 'none' and '' or format.vcodec
        format.codec_audio = format.acodec == nil and 'unknown' or format.acodec == 'none' and '' or format.acodec
        format.audio_sample_rate = format.asr and tostring(format.asr) .. 'Hz' or ''
    end

    for _, format in ipairs(all_formats) do
        format_special_fields(format)
    end

    ---@param raw_formats { [string]: any }
    ---@param properties string[]
    ---@return Format[]
    local function convert_to_format(raw_formats, properties)
        ---@type Format[]
        local formats = {}
        for i, format in ipairs(raw_formats) do
            local props = {}
            for _, prop in ipairs(properties) do
                props[prop] = tostring(format[prop] or '')
            end
            formats[i] = {
                properties = props,
                id = format.format_id,
                has_audio = format.acodec ~= nil and format.acodec ~= 'none',
            }
        end
        return formats
    end

    return {
        video_formats = convert_to_format(video_formats, opts.columns_video.all),
        audio_formats = convert_to_format(audio_formats, opts.columns_audio.all),
        video_active_id = requested_video,
        audio_active_id = requested_audio,
        auto = true,
        video_muxed = requested_video_muxed and (requested_audio == nil or requested_audio == ''),
        audio_disabled = false,
    }
end

get_url = function()
    local path, n = mp.get_property('path'), nil
    if not path then return nil end
    path, n = path:gsub('^ytdl://', '') -- Strip possible ytdl:// prefix.
    if n > 0 then return path end

    ---@param str string
    ---@return boolean
    local function is_url(str)
        -- adapted the regex from
        -- https://stackoverflow.com/questions/3809401/what-is-a-good-regular-expression-to-match-a-url
        return nil ~=
            str:match(
                '^[%w]-://[-a-zA-Z0-9@:%._\\+~#=]+%.' ..
                '[a-zA-Z0-9()][a-zA-Z0-9()]?[a-zA-Z0-9()]?[a-zA-Z0-9()]?[a-zA-Z0-9()]?[a-zA-Z0-9()]?' ..
                '[-a-zA-Z0-9()@:%_\\+.~#?&/=]*')
    end

    return is_url(path) and path or nil
end

---@type { [string]: Data }
local url_data = {}
local url_meta = { order = {}, failed = {} }

local function set_url_data(url, data)
    if not url_data[url] then
        url_meta.order[#url_meta.order + 1] = url
    end
    url_data[url] = data
    url_meta.failed[url] = nil
    while #url_meta.order > 20 do
        local old = table.remove(url_meta.order, 1)
        if old ~= url then
            url_data[old] = nil
            url_meta.failed[old] = nil
        else
            url_meta.order[#url_meta.order + 1] = old
        end
    end
end

---@param json string
---@return Data | nil
local function process_json_string(json)
    local json_table, err = utils.parse_json(json)

    if json_table == nil then
        if err == nil then err = 'unexpected error occurred' end
        msg.error('failed to parse JSON data: ' .. err)
        return
    end

    if json_table.formats == nil then
        msg.error('yt-dlp JSON data contains no formats')
        return
    end

    return process_json(json_table)
end

---@param video_id string
---@param audio_id string
---@return string
local function format_string(video_id, audio_id)
    if #video_id > 0 and #audio_id > 0 then
        return video_id .. '+' .. audio_id
    elseif #video_id > 0 then
        return video_id
    elseif #audio_id > 0 then
        return audio_id
    else
        return ''
    end
end

---@param formats Format[]
---@param id string
---@return Format | nil
local function find_format(formats, id)
    for _, format in ipairs(formats) do
        if format.id == id then return format end
    end
    return nil
end

---@param data Data
---@return string
local function best_audio_id(data)
    return (data.audio_formats[1] or {}).id or ''
end

---@param data Data
---@return string | nil
local function first_video_only_id(data)
    for _, format in ipairs(data.video_formats) do
        if not format.has_audio then return format.id end
    end
    return nil
end

---@param data Data
---@return table
local function state_copy(data)
    return {
        auto = data.auto and true or false,
        video_active_id = data.video_active_id,
        audio_active_id = data.audio_active_id,
        video_muxed = data.video_muxed and true or false,
        audio_disabled = data.audio_disabled and true or false,
    }
end

---@param data Data
---@param state table
---@return boolean
local function state_equals(data, state)
    return (data.auto and true or false) == state.auto
        and data.video_active_id == state.video_active_id
        and data.audio_active_id == state.audio_active_id
        and (data.video_muxed and true or false) == state.video_muxed
        and (data.audio_disabled and true or false) == state.audio_disabled
end

---@param data Data
---@param state table
local function state_apply(data, state)
    data.auto = state.auto
    data.video_active_id = state.video_active_id
    data.audio_active_id = state.audio_active_id
    data.video_muxed = state.video_muxed
    data.audio_disabled = state.audio_disabled
end

---@param data Data
---@return table
local function auto_state(data)
    local state = state_copy(data)
    state.auto = true
    return state
end

---@param data Data
---@param format Format
---@return table
local function video_format_state(data, format)
    local state = state_copy(data)
    state.auto = false
    state.video_active_id = format.id
    state.video_muxed = format.has_audio and true or false
    if format.has_audio then
        state.audio_active_id = ''
        state.audio_disabled = false
    elseif data.video_muxed or data.audio_active_id == nil or data.audio_active_id == '' then
        if not (data.audio_disabled and not data.video_muxed) then
            local audio_id = best_audio_id(data)
            state.audio_active_id = audio_id
            state.audio_disabled = audio_id == ''
        end
    end
    return state
end

---@param data Data
---@param format Format
---@return table | nil
local function audio_format_state(data, format)
    local state = state_copy(data)
    state.auto = false
    state.audio_active_id = format.id
    state.audio_disabled = false
    if state.video_muxed then
        local video_id = first_video_only_id(data)
        if not video_id then return nil end
        state.video_active_id = video_id
        state.video_muxed = false
    end
    return state
end

---@param data Data
---@param is_video boolean
---@return table
local function disabled_state(data, is_video)
    local state = state_copy(data)
    state.auto = false
    if is_video then
        state.video_active_id = ''
        state.video_muxed = false
        if data.video_muxed or data.audio_active_id == nil or data.audio_active_id == '' then
            if data.video_muxed or not data.audio_disabled then
                local audio_id = best_audio_id(data)
                state.audio_active_id = audio_id
                state.audio_disabled = audio_id == ''
            end
        end
    elseif data.video_muxed then
        state.audio_active_id = ''
        state.audio_disabled = false
        state.video_muxed = true
    else
        state.audio_active_id = ''
        state.audio_disabled = true
        state.video_muxed = false
    end
    return state
end

---@param url string
---@param data Data
---@param state table | nil
---@return boolean
local function apply_state(url, data, state)
    if not state or state_equals(data, state) then return false end
    state_apply(data, state)
    if url == (get_url() or mp.get_property('path')) then reload_resume() end
    return true
end

---@param data Data
---@param menu_type UIState
local function text_menu_open(data, menu_type)
    local formats = menu_type.is_video and data.video_formats or data.audio_formats
    local active_format = menu_type.is_video and data.video_active_id or data.audio_active_id
    local rows = {}

    if #formats > 0 then
        rows[#rows + 1] = { label = 'Auto', kind = 'auto', active = data.auto and true or false }
        for _, format in ipairs(formats) do
            rows[#rows + 1] = {
                label = format.label,
                kind = 'format',
                format = format,
                active = (not data.auto) and format.id == active_format,
            }
        end

        local disabled_label, disabled_active
        if menu_type.is_video then
            disabled_label = 'No video (audio only)'
            disabled_active = (not data.auto) and data.video_active_id == ''
        elseif data.video_muxed then
            disabled_label = 'Included in video'
            disabled_active = (not data.auto) and data.audio_active_id == '' and data.video_muxed
        else
            disabled_label = 'No audio (video only)'
            disabled_active = (not data.auto) and data.audio_active_id == ''
        end
        rows[#rows + 1] = {
            label = disabled_label,
            kind = 'disabled',
            active = disabled_active and true or false,
        }
        rows[#rows + 1] = {
            label = menu_type.to_other_type.type_capitalized .. ' menu',
            kind = 'other',
        }
    else
        rows[#rows + 1] = { label = 'no formats found', kind = 'none' }
        rows[#rows + 1] = {
            label = menu_type.to_other_type.type_capitalized .. ' menu',
            kind = 'other',
            active = true,
        }
    end

    local num_options = #rows
    local active = 0
    local selected = 1
    for i, row in ipairs(rows) do
        if row.active and active == 0 then active = i end
    end
    if active > 0 then
        selected = active
    elseif #formats > 0 then
        selected = 2
    end

    ---@param row table
    ---@return string
    local function choose_prefix(row)
        if row.kind == 'none' then return '   ' end
        local is_selected = row == rows[selected]
        if is_selected and row.active then return opts.selected_and_active
        elseif is_selected then return opts.selected_and_inactive end

        if row.active then return opts.unselected_and_active end
        return opts.unselected_and_inactive
    end

    local width, height

    ---@return integer
    local function get_scrolled_lines()
        local output_height = height - opts.text_padding_y * 2
        local screen_lines = math.max(math.floor(output_height / opts.font_size), 1)
        local max_scroll = math.max(num_options - screen_lines, 0)
        return math.min(math.max(selected - math.ceil(screen_lines / 2), 0), max_scroll)
    end

    local function draw_menu()
        local ass = assdraw.ass_new()

        if opts.curtain_opacity > 0 then
            local alpha = 255 - math.ceil(255 * opts.curtain_opacity)
            ass.text = string.format('{\\pos(0,0)\\rDefault\\an7\\1c&H000000&\\alpha&H%X&}', alpha)
            ass:draw_start()
            ass:rect_cw(0, 0, width, height)
            ass:draw_stop()
            ass:new_event()
        end

        local scrolled_lines = get_scrolled_lines()
        local pos_y = opts.shift_y + opts.text_padding_y - scrolled_lines * opts.font_size
        ass:pos(opts.shift_x + opts.text_padding_x, pos_y)
        local clipping_coordinates = '0,0,' .. width .. ',' .. height
        ass:append('{\\rDefault\\an7\\q2\\clip(' .. clipping_coordinates .. ')}' .. opts.style_ass_tags)

        for _, row in ipairs(rows) do
            ass:append(choose_prefix(row) .. row.label .. '\\N')
        end

        osd.data = ass.text
        osd:update()
    end

    local function update_dimensions()
        local _, h, aspect = mp.get_osd_size()
        if opts.scale_playlist_by_window then h = 720 end
        height = h
        width = height * aspect
        osd.res_y = height
        osd.res_x = width
        draw_menu()
    end

    update_dimensions()
    mp.observe_property('osd-dimensions', 'native', update_dimensions)

    ---@param amount integer
    local function selected_move(amount)
        selected = selected + amount
        if selected < 1 then selected = num_options
        elseif selected > num_options then selected = 1 end
        if osd_timer then
            osd_timer:kill()
            osd_timer:resume()
        end
        draw_menu()
    end

    ---@param keys string | nil
    ---@param name string
    ---@param func function
    ---@param opts table | nil
    local function bind_keys(keys, name, func, opts)
        if not keys then
            mp.add_forced_key_binding(keys, name, func, opts)
            return
        end
        local i = 1
        for key in keys:gmatch('[^%s]+') do
            local prefix = i == 1 and '' or i
            mp.add_forced_key_binding(key, name .. prefix, func, opts)
            i = i + 1
        end
    end

    ---@param keys string | nil
    ---@param name string
    local function unbind_keys(keys, name)
        if not keys then
            mp.remove_key_binding(name)
            return
        end
        local i = 1
        for key in keys:gmatch('[^%s]+') do
            local prefix = i == 1 and '' or i
            mp.remove_key_binding(name .. prefix)
            i = i + 1
        end
    end

    -- make sure observers are cleaned up
    if open_menu_state and open_menu_state == open_menu_state.to_menu and destructor then destructor() end
    destructor = function()
        unbind_keys(opts.up_binding, 'move_up')
        unbind_keys(opts.down_binding, 'move_down')
        unbind_keys(opts.select_binding, 'select')
        unbind_keys(opts.close_menu_binding, 'close')
        mp.unobserve_property(update_dimensions)
    end

    osd_timer:kill()
    if opts.menu_timeout > 0 then
        osd_timer.timeout = opts.menu_timeout
        osd_timer:resume()
    end

    bind_keys(opts.up_binding, 'move_up', function() selected_move(-1) end, { repeatable = true })
    bind_keys(opts.down_binding, 'move_down', function() selected_move(1) end, { repeatable = true })
    bind_keys(opts.close_menu_binding, 'close', menu_close)
    bind_keys(opts.select_binding, 'select', function()
        local row = rows[selected]
        if not row then return end
        if row.kind == 'none' then return end
        if row.kind == 'other' then
            mp.unobserve_property(update_dimensions)
            if menu_type.is_video then audio_formats_toggle()
            else video_formats_toggle() end
            return
        end
        if current_url == nil then
            menu_close()
            return
        end

        local url = current_url
        local data = url_data[url]
        if not data then
            menu_close()
            return
        end

        local state
        if row.kind == 'auto' then
            state = auto_state(data)
        elseif row.kind == 'format' then
            if menu_type.is_video then
                state = video_format_state(data, row.format)
            else
                state = audio_format_state(data, row.format)
            end
        elseif row.kind == 'disabled' then
            state = disabled_state(data, menu_type.is_video)
        end

        menu_close()
        if not state then
            osd_message('no matching video-only format available', 2)
            return
        end
        apply_state(url, data, state)
    end)

    osd.hidden = false
    draw_menu()
end

---Check if property is same for all formats
---@param formats Format[]
---@param properties string[]
---@return { [string]: boolean }
local function identical_for_all(formats, properties)
    ---@param formats Format[]
    ---@param prop string
    ---@return boolean
    local function all_formats_same_value(formats, prop)
        local first_value = nil
        for _, format in ipairs(formats) do
            first_value = first_value or format.properties[prop]
            if format.properties[prop] ~= first_value then return false end
        end
        return true
    end

    local identical_props = {}
    for _, prop in ipairs(properties) do
        identical_props[prop] = all_formats_same_value(formats, prop)
    end
    return identical_props
end

---@param formats Format[]
---@param columns string[]
---@param column_align_left boolean[]
---@return string[]
local function format_table(formats, columns, column_align_left)
    local column_widths = {}
    for _, format in pairs(formats) do
        for col, prop in ipairs(columns) do
            local width = format.properties[prop]:len()
            if not column_widths[col] or column_widths[col] < width then
                column_widths[col] = width
            end
        end
    end

    local identical_columns = #formats < 2 and {} or identical_for_all(formats, columns)

    local show_columns = {}
    for i, width in ipairs(column_widths) do
        local prop = columns[i]
        if width > 0 and not (opts.hide_identical_columns and identical_columns[prop]) then
            show_columns[#show_columns + 1] = {
                prop = prop,
                width = width,
                align_left = column_align_left[prop]
            }
        end
    end

    local spacing = 2
    ---@type string[]
    local rows = {}
    for i, format in ipairs(formats) do
        local row = {}
        for j, column in ipairs(show_columns) do
            -- lua errors out with width > 99 ("invalid conversion specification")
            local width = math.min(column.width * (column.align_left and -1 or 1), 99)
            row[j] = string.format('%' .. width .. 's', format.properties[column.prop] or '')
        end
        rows[i] = table.concat(row, string.format('%' .. spacing .. 's', '')):gsub('%s+$', '')
    end
    return rows
end

---@param formats Format[]
---@param menu_type UIState
local function ensure_menu_data_filled(formats, menu_type)
    if formats[1] and formats[1].label == nil then
        local columns = menu_type.is_video and opts.columns_video or opts.columns_audio
        local labels = format_table(formats, columns.all, columns.all_align_left)
        for i, format in ipairs(formats) do format.label = labels[i] end
    end
end

---@param menu_type UIState
local function loading_message(menu_type)
    menu_type = menu_type.to_fetching
    osd_message('fetching available ' .. menu_type.type .. ' formats...', 30)
    open_menu_state = menu_type
end

---@param menu_type UIState
function menu_open(menu_type)
    if not current_url then return end
    menu_type = menu_type.to_menu

    local data = url_data[current_url]
    if not data then
        if opts.fetch_formats then
            if url_meta.failed[current_url] then
                url_meta.failed[current_url] = nil
                loading_message(menu_type)
                reload_resume()
                return
            end
            loading_message(menu_type)
            return
        end

        -- shallow clone so that each url has its own active format ids
        data = {}
        for k, v in pairs(opts.predefined_data) do
            data[k] = v
        end
        data.auto = true
        data.video_muxed = false
        data.audio_disabled = false
        set_url_data(current_url, data)
    end
    local formats = menu_type.is_video and data.video_formats or data.audio_formats

    msg.verbose('current ytdl-format: ' .. mp.get_property('ytdl-format', ''))

    ensure_menu_data_filled(formats, menu_type)
    text_menu_open(data, menu_type)
    open_menu_state = menu_type
end

function menu_close()
    if destructor then
        destructor()
        destructor = nil
    end
    if not osd.hidden then hide_osd() end
    open_menu_state = nil
end

---@param menu_type UIState
local function toggle_menu(menu_type)
    if open_menu_state and open_menu_state.type == menu_type.type then
        menu_close()
        return
    end

    if current_url == nil then return end

    menu_open(menu_type)
end

function video_formats_toggle() toggle_menu(states.video_menu) end
function audio_formats_toggle() toggle_menu(states.audio_menu) end

-- keybind to launch menu
mp.add_key_binding(nil, 'video_formats_toggle', video_formats_toggle)
mp.add_key_binding(nil, 'audio_formats_toggle', audio_formats_toggle)
mp.add_key_binding(nil, 'reload', reload_resume)

mp.register_event('start-file', function()
    local new_url = get_url()
    local url_changed = current_url ~= new_url
    current_url = new_url

    -- new path isn't an url
    if not new_url then return menu_close() end

    -- open or update menu
    if opts.start_with_menu and url_changed or open_menu_state then
        menu_open(open_menu_state or states.video_menu)
    end
end)

-- run before ytdl_hook, which uses a priority of 10
mp.add_hook('on_load', 9, function()
    local path = get_url() or mp.get_property('path')
    local data = url_data[path]
    if not data or data.auto then return end
    if not (data.video_active_id and data.audio_active_id) then return end
    local format = format_string(data.video_active_id, data.audio_active_id)
    if format == '' then return end
    msg.verbose('setting ytdl-format: ' .. format)
    mp.set_property('file-local-options/ytdl-format', format)
end)

---@param url string
---@param format_id string
mp.register_script_message('video-format-set', function(url, format_id)
    menu_close()
    local data = url_data[url]
    if not data then return end
    local format = find_format(data.video_formats, format_id)
    if not format then return end
    apply_state(url, data, video_format_state(data, format))
end)

---@param url string
---@param format_id string
mp.register_script_message('audio-format-set', function(url, format_id)
    menu_close()
    local data = url_data[url]
    if not data then return end
    local format = find_format(data.audio_formats, format_id)
    if not format then return end
    apply_state(url, data, audio_format_state(data, format))
end)

mp.observe_property('user-data/mpv/ytdl/json-subprocess-result', 'native', function(_, ytdl_result)
    if not ytdl_result then
        -- property gets deleted in on_after_end_file hook
        return
    end

    if not current_url or get_url() ~= current_url then return end

    local function fetch_failed()
        url_meta.failed[current_url] = true
        if open_menu_state and open_menu_state == open_menu_state.to_fetching then
            open_menu_state = nil
        end
        osd_message('fetching formats failed...', 2)
    end

    local json = ytdl_result.stdout
    if ytdl_result.status ~= 0 or not json or json == '' then
        fetch_failed()
        return
    end

    local parsed = process_json_string(json)
    if not parsed then
        fetch_failed()
        return
    end

    local existing = url_data[current_url]
    if not existing or existing.auto then
        set_url_data(current_url, parsed)
    else
        url_meta.failed[current_url] = nil
    end
    if open_menu_state and open_menu_state == open_menu_state.to_fetching then
        menu_open(open_menu_state)
    end
end)
