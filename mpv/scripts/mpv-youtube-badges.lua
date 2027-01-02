-- Minimal stream badges for mpv YouTube Layout.
-- Publishes an ordered native list through user-data/youtube_badges/list; the
-- controller owns all drawing and styling.
local mp = require "mp"
local utils = require "mp.utils"
local get, native = mp.get_property, mp.get_property_native

local property = "user-data/youtube_badges/list"
local loaded, pending, last = false, false, nil
local ytdlLanguage, ytdlBitrate

local languageCodes = {
    ara = "ar", ben = "bn", bul = "bg", cat = "ca", ces = "cs", chi = "zh",
    cze = "cs", dan = "da", deu = "de", dut = "nl", ell = "el", eng = "en",
    est = "et", eus = "eu", fas = "fa", fin = "fi", fra = "fr", fre = "fr",
    ger = "de", glg = "gl", gre = "el", guj = "gu", heb = "he", hin = "hi",
    hrv = "hr", hun = "hu", ind = "id", ita = "it", jpn = "ja", kan = "kn",
    kor = "ko", lav = "lv", lit = "lt", mal = "ml", mar = "mr", nld = "nl",
    nno = "nn", nob = "nb", nor = "no", pan = "pa", per = "fa", pol = "pl",
    por = "pt", ron = "ro", rum = "ro", rus = "ru", slk = "sk", slo = "sk",
    slv = "sl", spa = "es", srp = "sr", swe = "sv", tam = "ta", tel = "te",
    tha = "th", tur = "tr", ukr = "uk", urd = "ur", vie = "vi", zho = "zh",
}
local videoCodecs = { av1 = "AV1", hevc = "HEVC", h265 = "HEVC", h264 = "AVC", avc = "AVC", vp9 = "VP9" }
local audioCodecs = {
    aac = "AAC", ac3 = "DD", alac = "ALAC", dts = "DTS", eac3 = "DD+",
    flac = "FLAC", mp3 = "MP3", opus = "OPUS", truehd = "TRUEHD", vorbis = "VORBIS",
}
local channelNames = { [6] = "5.1", [7] = "6.1", [8] = "7.1" }

local function lower(value) return tostring(value or ""):lower() end

local function firstPositive(...)
    for i = 1, select("#", ...) do
        local value = tonumber((select(i, ...)))
        if value and value > 0 then return value end
    end
    return nil
end

local function ytdlBitrateFrom(parsed)
    if type(parsed) ~= "table" then return nil end
    if type(parsed.requested_formats) == "table" then
        for _, format in ipairs(parsed.requested_formats) do
            if type(format) == "table" and lower(format.vcodec) ~= "none"
                and lower(format.vcodec) ~= "" then
                local value = firstPositive(format.vbr, format.tbr)
                if value then return value * 1000 end
            end
        end
    end
    local value = firstPositive(parsed.vbr, parsed.tbr)
    if value then return value * 1000 end
    return nil
end

local function bitrateLabel(value)
    value = tonumber(value)
    if not value or value <= 0 then return nil end
    if value >= 1000000 then return string.format("%.1f Mbps", value / 1000000) end
    if value >= 1000 then return string.format("%.0f kbps", value / 1000) end
    return nil
end

local function bitrateValue(isVideo, hasAudio, vtrack, atrack)
    local value
    if isVideo then
        value = firstPositive(vtrack["demux-bitrate"], get("video-bitrate"))
    elseif hasAudio then
        value = firstPositive(atrack["demux-bitrate"], get("audio-bitrate"))
    end
    if not value then value = ytdlBitrate end
    if not value then
        local size = tonumber(get("file-size"))
        local duration = tonumber(get("duration"))
        if size and size > 0 and duration and duration > 0 then
            value = size * 8 / duration
        end
    end
    return value
end

local function languageTag(value)
    local text = lower(value):match("^%s*(.-)%s*$")
    local primary = text:match("^([%a]+)")
    if not primary or primary == "und" or primary == "mul" or primary == "zxx" then return nil end
    local code = languageCodes[primary] or primary
    if #code < 2 or #code > 3 then return nil end
    return code:upper()
end

local function resolutionLabel(video)
    local w = tonumber(video.dw) or tonumber(video.w)
    local h = tonumber(video.dh) or tonumber(video.h)
    if not w or not h or w < 1 or h < 1 then return nil end
    local short = math.min(w, h)
    if short >= 2000 then return "4K" end
    if short >= 1400 then return "1440p" end
    if short >= 1000 then return "1080p" end
    if short >= 700 then return "720p" end
    if short >= 560 then return "576p" end
    if short >= 460 then return "480p" end
    if short >= 340 then return "360p" end
    if short >= 220 then return "240p" end
    if short >= 130 then return "144p" end
    return nil
end

local function is10Bit(pixelformat)
    local pf = lower(pixelformat)
    return pf:match("p10") or pf:match("p010") or pf:match("10le$") or pf:match("10be$")
        or pf:match("rgb10") or pf:match("bgr10") or false
end

local function visualLabel(video)
    local gamma = lower(video.gamma)
    if gamma == "pq" or gamma == "smpte2084" then return "HDR10" end
    if gamma == "hlg" then return "HLG" end
    if is10Bit(video.pixelformat) then return "10-BIT" end
    return nil
end

local function collect()
    local out = {}
    if not loaded then return out end

    local video = native("video-params", {}) or {}
    local vtrack = native("current-tracks/video", {}) or {}
    local isVideo = vtrack.type == "video" and not vtrack.image and not vtrack.albumart
    local audio = native("audio-params", {}) or {}
    local atrack = native("current-tracks/audio", {}) or {}
    local hasAudio = atrack.type == "audio"
    if isVideo then
        local resolution = resolutionLabel(video)
        if resolution then out[#out+1] = { id = "resolution", icon = "resolution", text = resolution } end
        local visual = visualLabel(video)
        if visual then
            out[#out+1] = { id = "visual", icon = visual == "10-BIT" and "depth" or "hdr", text = visual }
        end
        local codec = videoCodecs[lower(vtrack.codec or get("video-format"))]
        if codec then out[#out+1] = { id = "video", icon = "codec", text = codec } end
    end

    local bitrate = bitrateLabel(bitrateValue(isVideo, hasAudio, vtrack, atrack))
    if bitrate then out[#out+1] = { id = "bitrate", icon = "bitrate", text = bitrate } end

    if hasAudio then
        local parts = {}
        local codec = audioCodecs[lower(atrack.codec)]
        if codec then parts[#parts+1] = codec end
        local count = tonumber(audio["channel-count"]) or tonumber(atrack["audio-channels"])
            or tonumber(atrack["demux-channel-count"])
        local channels = count and channelNames[count]
        if channels then parts[#parts+1] = channels end
        local language = languageTag(atrack.lang) or languageTag(ytdlLanguage)
        if language then parts[#parts+1] = language end
        if #parts > 0 then
            out[#out+1] = { id = "audio", icon = "audio", text = table.concat(parts, " ") }
        end
    end

    local subtitle = native("current-tracks/sub", {}) or {}
    if native("sub-visibility") and subtitle.type == "sub" then
        local language = languageTag(subtitle.lang)
        if language then
            out[#out+1] = { id = "subtitle", icon = "subtitle", text = language }
        else
            out[#out+1] = { id = "subtitle", text = "CC" }
        end
    end

    return out
end

local function publish()
    if not loaded then return end
    local list = collect()
    local data = #list == 0 and "[]" or utils.format_json(list)
    if data ~= last then
        last = data
        mp.set_property_native(property, list)
    end
end

local function schedule()
    if not loaded or pending then return end
    pending = true
    mp.add_timeout(.05, function()
        pending = false
        if loaded then
            publish()
        elseif last ~= "[]" then
            last = "[]"
            mp.set_property_native(property, {})
        end
    end)
end

local function clear()
    if last ~= "[]" then
        last = "[]"
        mp.set_property_native(property, {})
    end
end

mp.register_event("file-loaded", function()
    loaded = true
    schedule()
end)
mp.register_event("end-file", function()
    loaded = false
    ytdlLanguage, ytdlBitrate = nil, nil
    clear()
end)

for _, name in ipairs({
    "video-params", "audio-params", "current-tracks/video", "current-tracks/audio",
    "current-tracks/sub", "track-list", "video-bitrate", "audio-bitrate",
    "file-size", "duration",
}) do
    mp.observe_property(name, "native", function()
        if loaded then schedule() end
    end)
end
mp.observe_property("sub-visibility", "bool", function()
    if loaded then schedule() end
end)
mp.observe_property("user-data/mpv/ytdl/json-subprocess-result", "native", function(_, value)
    ytdlLanguage, ytdlBitrate = nil, nil
    if type(value) == "table" and type(value.stdout) == "string" and value.stdout ~= "" then
        local parsed = utils.parse_json(value.stdout)
        if type(parsed) == "table" then
            if type(parsed.language) == "string" then ytdlLanguage = parsed.language end
            ytdlBitrate = ytdlBitrateFrom(parsed)
        end
    end
    if loaded then schedule() end
end)

if not native("idle-active") and get("path", "") ~= "" then
    loaded = true
    schedule()
else
    clear()
end
