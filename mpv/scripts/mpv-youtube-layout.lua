-- mpv YouTube Layout. All drawing, input regions and pointer coordinates share
-- one logical canvas. Keep this file self contained for drop-in installs.
local mp = require "mp"
local utils = require "mp.utils"
local assdraw = require "mp.assdraw"
local opts = {
    scale = 1, hideDelay = 2.6, pauseHideDelay = 3, skipBy = 5, skipByMore = 10, volumeStep = 5,
    showShortcutTooltip = true, showChapterTooltip = true, thumbnails = true, preloadThumbnails = true,
    thumbnailSize = 360, playlistScrollStep = .21, shortcuts = true, badges = true,
    font = "Arial", seekbarFgColor = "3300FF",
    preferEnglishDialogue = true, repairClosedCaptions = true,
}
local layout="mpv-youtube-layout"
local workerOption=layout.."-worker"
local get, num, native = mp.get_property, mp.get_property_number, mp.get_property_native
local set, cmd, clock = mp.set_property_native, mp.commandv, mp.get_time
local fmt, min, max, floor, abs = string.format, math.min, math.max, math.floor, math.abs
local function clamp(x, a, b) return max(a, min(x, b)) end
local function round(x) return floor(x + .5) end
local windows=package.config:sub(1,1)=="\\"
local tmp=windows and (os.getenv("TEMP") or os.getenv("TMP")) or (os.getenv("TMPDIR") or "/tmp")
local function tempBase(token) return utils.join_path(tmp,layout.."-"..token) end

-- The same file runs in a private, paused mpv for local scrubbing. Keep the
-- demuxer and decoder open across seeks. Only one numeric request can be in
-- flight, and a rename publishes each complete frame to the parent.
local function previewWorker(base)
    local ready,busy=false,false
    local last=clock()
    mp.register_event("playback-restart",function()
        ready=true
        if not busy then return end
        local frame=mp.command_native({"screenshot-raw","video","bgra"})
        if not frame or frame.format~="bgra" then return cmd("quit",1) end
        local file=io.open(base..".part","wb")
        if not file then return cmd("quit",1) end
        local bytes=frame.w*4
        if frame.stride==bytes then file:write(frame.data)
        else
            for row=0,frame.h-1 do
                local off=row*frame.stride
                file:write(frame.data:sub(off+1,off+bytes))
            end
        end
        file:close()
        if not os.rename(base..".part",base..".ready") then return cmd("quit",1) end
        busy=false
        last=clock()
    end)
    mp.add_periodic_timer(.008,function()
        if clock()-last>20 then return cmd("quit") end
        if busy or not ready then return end
        local req=io.open(base..".req","r")
        if not req then return end
        local t=tonumber(req:read("*l"))
        local mode=req:read("*l")
        req:close()
        if not t or not os.remove(base..".req") then return end
        last,busy=clock(),true
        cmd("seek",t,mode=="quick" and "absolute+keyframes" or "absolute+exact")
    end)
end
local token=mp.get_opt(workerOption)
if token and token:match("^%d+%-%d+%-%d+$") then
    previewWorker(tempBase(token))
    return
end
require("mp.options").read_options(opts,layout)

local function timecode(t)
    t = max(0, floor(t or 0))
    if t >= 3600 then return fmt("%d:%02d:%02d", floor(t/3600), floor(t/60)%60, t%60) end
    return fmt("%d:%02d", floor(t/60), t%60)
end
local function clean(s) return tostring(s or ""):gsub("[%c]+"," "):gsub("^%s+",""):gsub("%s+$","") end
-- Measure in ems, without splitting UTF-8 characters when shortening a title.
local function fit(s, size, limit)
    s = clean(s)
    local w = 0
    for i,c in s:gmatch("()([%z\1-\127\194-\244][\128-\191]*)") do
        local em = c:match("[ilI'.,:!| ]") and .29 or c:match("[mwMW@]") and .89
            or #c >= 3 and 1 or c:match("%u") and .72 or .565
        w = w + em*size
        if limit and w > limit - size then return s:sub(1,i-1).."…",limit end
    end
    return s,w
end
local W,H,scale,X,Y,now,opacity,events,hits,hot
local red,white,black = opts.seekbarFgColor, "FFFFFF","000000"
local overlay = mp.create_osd_overlay("ass-events")
overlay.z = 1000
local s = {playlist={},fade=1, last=clock(), frame=0, chapters={}, tracks={}, mx=-1, my=-1,
    spin=0, vol=0, seek=0, dock=0, grid=0, stats=false, offset=0, page=0, actions={}, keys={},
    panelScroll=0, panelVelocity=0, menuDir=0, toggles={}, badges={}}
local function wake() s.last=clock() s.refresh=0 end
local function flash(label, icon)
    s.flash={text=label,icon=icon,at=clock()}
end
local function chapterAt(t)
    local a,b = 0,#s.chapters
    while a<b do
        local i = math.ceil((a+b)/2)
        if s.chapters[i].time<=t then a=i else b=i-1 end
    end
    return a,s.chapters[a]
end
local function title(c,i) return c.title and c.title~="" and c.title or "Chapter "..i end
local function inside(x,y,w,h) return X>=x and X<x+w and Y>=y and Y<y+h end
local function region(id,x,y,w,h,fn,tip,action)
    local item={id=id,x=x,y=y,w=w,h=h,fn=fn,tip=tip,action=action}
    hits[#hits+1]=item
    if inside(x,y,w,h) then hot=item return true end
end
local function color(c,a)
    return fmt("\\1c&H%s&\\alpha&H%02X&",c or white,round(255*(1-clamp((a or 1)*opacity,0,1))))
end
local function box(x,y,w,h,r,c,a)
    if w<=0 or h<=0 or opacity<=0 then return end
    local p=assdraw.ass_new()
    p:an(7)
    p:pos(x,y)
    p:append("{\\bord0\\shad0"..color(c,a).."}")
    p:draw_start()
    r = min(r or 0,w/2,h/2)
    if r>0 then p:round_rect_cw(0,0,w,h,r) else p:rect_cw(0,0,w,h) end
    p:draw_stop()
    events[#events+1]=p.text
end
local function dot(x,y,r,c,a) box(x-r,y-r,r*2,r*2,r,c,a) end
local escaped,escapeCount={},0
local function label(x,y,str,size,align,bold,c,a,shadow)
    if opacity<=0 then return end
    str=clean(str)
    if str=="" then return end
    if not escaped[str] then
        if escapeCount>600 then escaped,escapeCount={},0 end
        escaped[str]=mp.command_native({"escape-ass",str})
        escapeCount=escapeCount+1
    end
    events[#events+1]=fmt("{\\an%d\\pos(%.2f,%.2f)\\q2\\fn%s\\fs%.2f\\b%d\\bord0\\shad0%s%s}%s",
        align or 5,x,y,opts.font,size*1.12,bold and 1 or 0,color(c,a),
        shadow and "\\shad1\\4a&H80&" or "",escaped[str])
end

-- Vector icons. Coordinates are local to a 24 by 24 view box.
local paths={
    play="m 11.33 5.73 l 7.26 3.33 b 6.26 2.74 5 3.46 5 4.62 b 5 4.62 5 4.62 5 4.62 l 5 19.37 b 5 20.53 6.26 21.25 7.26 20.67 b 7.26 20.67 7.26 20.67 7.26 20.67 l 11.33 18.27 b 11.33 18.27 11.33 18.27 11.33 18.27 b 11.33 18.27 11.33 18.27 11.33 18.27 l 11.33 5.73 b 11.33 5.73 11.33 5.73 11.33 5.73 b 11.33 5.73 11.33 5.73 11.33 5.73 m 11.33 5.73 l 11.33 5.73 b 11.33 5.73 11.33 5.73 11.33 5.73 b 11.33 5.73 11.33 5.73 11.33 5.73 l 11.33 18.27 b 11.33 18.27 11.33 18.27 11.33 18.27 b 11.33 18.27 11.33 18.27 11.33 18.27 l 22 12 b 22 12 22 12 22 12 b 22 12 22 12 22 12 l 22 12 l 11.33 5.73 b 11.33 5.73 11.33 5.73 11.33 5.73 b 11.33 5.73 11.33 5.73 11.33 5.73",
    pause="m 8.5 3 l 6.5 3 b 6.1 3 5.72 3.15 5.43 3.43 b 5.15 3.72 5 4.1 5 4.5 l 5 19.5 b 5 19.89 5.15 20.27 5.43 20.56 b 5.72 20.84 6.1 21 6.5 21 l 8.5 21 b 8.89 21 9.27 20.84 9.56 20.56 b 9.84 20.27 10 19.89 10 19.5 l 10 4.5 b 10 4.1 9.84 3.72 9.56 3.43 b 9.27 3.15 8.89 3 8.5 3 m 17.5 3 l 15.5 3 b 15.1 3 14.72 3.15 14.43 3.43 b 14.15 3.72 14 4.1 14 4.5 l 14 19.5 b 14 19.89 14.15 20.27 14.43 20.56 b 14.72 20.84 15.1 21 15.5 21 l 17.5 21 b 17.89 21 18.27 20.84 18.56 20.56 b 18.84 20.27 19 19.89 19 19.5 l 19 4.5 l 19 4.5 b 19 4.1 18.84 3.72 18.56 3.43 b 18.27 3.15 17.89 3 17.5 3",
    next="m 20 20 b 20.26 20 20.51 19.89 20.7 19.7 b 20.89 19.51 21 19.26 21 19 l 21 5 b 21 4.73 20.89 4.48 20.7 4.29 b 20.51 4.1 20.26 4 20 4 b 19.73 4 19.48 4.1 19.29 4.29 b 19.1 4.48 19 4.73 19 5 l 19 19 b 19 19.26 19.1 19.51 19.29 19.7 b 19.48 19.89 19.73 20 20 20 m 5.04 19.77 l 18 12 l 5.04 4.22 b 4.84 4.1 4.6 4.03 4.36 4.03 b 4.12 4.03 3.89 4.09 3.68 4.21 b 3.47 4.32 3.3 4.49 3.18 4.7 b 3.06 4.91 2.99 5.14 3 5.38 l 3 18.61 b 2.99 18.85 3.06 19.08 3.18 19.29 b 3.3 19.5 3.47 19.67 3.68 19.79 b 3.89 19.9 4.12 19.96 4.36 19.96 b 4.6 19.96 4.84 19.89 5.04 19.77",
    prev="m 4 4 b 3.73 4 3.48 4.1 3.29 4.29 b 3.1 4.48 3 4.73 3 5 l 3 19 b 3 19.26 3.1 19.51 3.29 19.7 b 3.48 19.89 3.73 20 4 20 b 4.26 20 4.51 19.89 4.7 19.7 b 4.89 19.51 5 19.26 5 19 l 5 5 b 5 4.73 4.89 4.48 4.7 4.29 b 4.51 4.1 4.26 4 4 4 m 18.95 4.23 l 6 12 l 18.95 19.77 b 19.15 19.89 19.39 19.96 19.63 19.96 b 19.87 19.97 20.1 19.91 20.31 19.79 b 20.52 19.67 20.69 19.5 20.81 19.29 b 20.93 19.09 21 18.85 21 18.61 l 21 5.38 b 20.99 5.14 20.93 4.91 20.81 4.7 b 20.69 4.5 20.52 4.33 20.31 4.21 b 20.1 4.09 19.87 4.03 19.63 4.03 b 19.39 4.04 19.15 4.1 18.95 4.23",
    speaker="m 11.6 2.08 l 11.48 2.14 l 3.91 6.68 b 3.02 7.21 2.28 7.97 1.77 8.87 b 1.26 9.77 1 10.79 1 11.83 l 1 12.16 l 1.01 12.56 b 1.07 13.52 1.37 14.46 1.87 15.29 b 2.38 16.12 3.08 16.81 3.91 17.31 l 11.48 21.85 b 11.63 21.94 11.8 21.99 11.98 21.99 b 12.16 22 12.33 21.95 12.49 21.87 b 12.64 21.78 12.77 21.65 12.86 21.5 b 12.95 21.35 13 21.17 13 21 l 13 3 b 12.99 2.83 12.95 2.67 12.87 2.52 b 12.8 2.37 12.68 2.25 12.54 2.16 b 12.41 2.07 12.25 2.01 12.08 2 b 11.92 1.98 11.75 2.01 11.6 2.08",
    wave="m 15.53 7.05 b 15.35 7.22 15.25 7.45 15.24 7.7 b 15.23 7.95 15.31 8.19 15.46 8.38 l 15.53 8.46 l 15.7 8.64 b 16.09 9.06 16.39 9.55 16.61 10.08 l 16.7 10.31 b 16.9 10.85 17 11.42 17 12 l 16.99 12.24 b 16.96 12.73 16.87 13.22 16.7 13.68 l 16.61 13.91 b 16.36 14.51 15.99 15.07 15.53 15.53 b 15.35 15.72 15.25 15.97 15.26 16.23 b 15.26 16.49 15.37 16.74 15.55 16.92 b 15.73 17.11 15.98 17.21 16.24 17.22 b 16.5 17.22 16.76 17.12 16.95 16.95 b 17.6 16.29 18.11 15.52 18.46 14.67 l 18.59 14.35 b 18.82 13.71 18.95 13.03 18.99 12.34 l 19 12 b 18.99 11.19 18.86 10.39 18.59 9.64 l 18.46 9.32 b 18.15 8.57 17.72 7.89 17.18 7.3 l 16.95 7.05 l 16.87 6.98 b 16.68 6.82 16.43 6.74 16.19 6.75 b 15.94 6.77 15.71 6.87 15.53 7.05 m 18.36 4.22 b 18.18 4.39 18.08 4.62 18.07 4.87 b 18.05 5.12 18.13 5.36 18.29 5.56 l 18.36 5.63 l 18.66 5.95 b 19.36 6.72 19.91 7.6 20.31 8.55 l 20.47 8.96 b 20.82 9.94 21 10.96 21 11.99 l 20.98 12.44 b 20.94 13.32 20.77 14.19 20.47 15.03 l 20.31 15.44 b 19.86 16.53 19.19 17.52 18.36 18.36 b 18.17 18.55 18.07 18.8 18.07 19.07 b 18.07 19.33 18.17 19.59 18.36 19.77 b 18.55 19.96 18.8 20.07 19.07 20.07 b 19.33 20.07 19.59 19.96 19.77 19.77 b 20.79 18.75 21.61 17.54 22.16 16.2 l 22.35 15.7 b 22.72 14.68 22.93 13.62 22.98 12.54 l 23 12 b 22.99 10.73 22.78 9.48 22.35 8.29 l 22.16 7.79 b 21.67 6.62 20.99 5.54 20.15 4.61 l 19.77 4.22 l 19.7 4.15 b 19.51 3.99 19.26 3.91 19.02 3.93 b 18.77 3.94 18.53 4.04 18.36 4.22",
    mute="m 21.29 8.29 l 19 10.58 l 16.7 8.29 l 16.63 8.22 b 16.43 8.07 16.19 7.99 15.95 8 b 15.7 8.01 15.47 8.12 15.29 8.29 b 15.12 8.47 15.01 8.7 15 8.95 b 14.99 9.19 15.07 9.43 15.22 9.63 l 15.29 9.7 l 17.58 12 l 15.29 14.29 b 15.19 14.38 15.12 14.49 15.06 14.61 b 15.01 14.73 14.98 14.87 14.98 15 b 14.98 15.13 15.01 15.26 15.06 15.39 b 15.11 15.51 15.18 15.62 15.28 15.71 b 15.37 15.81 15.48 15.88 15.6 15.93 b 15.73 15.98 15.86 16.01 15.99 16.01 b 16.12 16.01 16.26 15.98 16.38 15.93 b 16.5 15.87 16.61 15.8 16.7 15.7 l 19 13.41 l 21.29 15.7 l 21.36 15.77 b 21.56 15.93 21.8 16.01 22.05 15.99 b 22.29 15.98 22.53 15.88 22.7 15.7 b 22.88 15.53 22.98 15.29 22.99 15.05 b 23 14.8 22.93 14.56 22.77 14.36 l 22.7 14.29 l 20.41 12 l 22.7 9.7 b 22.8 9.61 22.87 9.5 22.93 9.38 b 22.98 9.26 23.01 9.12 23.01 8.99 b 23.01 8.86 22.98 8.73 22.93 8.6 b 22.88 8.48 22.81 8.37 22.71 8.28 b 22.62 8.18 22.51 8.11 22.39 8.06 b 22.26 8.01 22.13 7.98 22 7.98 b 21.87 7.98 21.73 8.01 21.61 8.06 b 21.49 8.12 21.38 8.19 21.29 8.29",
    close="m 20.4 5.29 l 18.71 3.6 l 12 10.31 l 5.29 3.6 l 3.6 5.29 l 10.31 12 l 3.6 18.71 l 5.29 20.4 l 12 13.69 l 18.71 20.4 l 20.4 18.71 l 13.69 12",
    up="m 12 6 l 3 15 l 5.12 17.12 l 12 10.25 l 18.88 17.12 l 21 15",
    right="m 6.44 18.88 l 13.31 12 l 6.44 5.12 l 8.56 3 l 17.56 12 l 8.56 21",
    back="m 17.56 18.88 l 10.69 12 l 17.56 5.12 l 15.44 3 l 6.44 12 l 15.44 21",
    ff="m 0 5.68 l 0 18.36 b 0 19.89 1.58 20.77 2.72 19.88 l 11.42 12.94 l 11.42 18.36 b 11.42 19.89 13 20.78 14.14 19.88 l 24 12.03 l 14.15 4.18 b 13.01 3.26 11.42 4.15 11.42 5.68 l 11.42 11.1 l 2.73 4.16 b 1.58 3.26 0 4.15 0 5.68",
    rewind="m 24 5.68 b 24 4.15 22.42 3.26 21.28 4.16 l 12.56 11.12 l 12.56 5.68 b 12.56 4.15 10.99 3.26 9.85 4.16 l 0 12.03 l 9.85 19.89 b 10.97 20.78 12.56 19.91 12.56 18.37 l 12.56 12.94 l 21.26 19.88 b 22.38 20.78 23.97 19.89 23.97 18.37 l 23.97 5.68",
    full="m 10 3 l 3 3 l 3 10 b 3 10.26 3.1 10.51 3.29 10.7 b 3.48 10.89 3.73 11 4 11 b 4.26 11 4.51 10.89 4.7 10.7 b 4.89 10.51 5 10.26 5 10 l 5 6.41 l 9.29 10.7 l 9.36 10.77 b 9.56 10.92 9.8 11 10.04 10.99 b 10.29 10.98 10.52 10.87 10.7 10.7 b 10.87 10.52 10.98 10.29 10.99 10.04 b 11 9.8 10.92 9.56 10.77 9.36 l 10.7 9.29 l 6.41 5 l 10 5 b 10.26 5 10.51 4.89 10.7 4.7 b 10.89 4.51 11 4.26 11 4 b 11 3.73 10.89 3.48 10.7 3.29 b 10.51 3.1 10.26 3 10 3 m 20 13 b 19.73 13 19.48 13.1 19.29 13.29 b 19.1 13.48 19 13.73 19 14 l 19 17.58 l 14.7 13.29 l 14.63 13.22 b 14.43 13.07 14.19 12.99 13.95 13 b 13.7 13.01 13.47 13.12 13.29 13.29 b 13.12 13.47 13.01 13.7 13 13.95 b 12.99 14.19 13.07 14.43 13.22 14.63 l 13.29 14.7 l 17.58 19 l 14 19 b 13.73 19 13.48 19.1 13.29 19.29 b 13.1 19.48 13 19.73 13 20 b 13 20.26 13.1 20.51 13.29 20.7 b 13.48 20.89 13.73 21 14 21 l 21 21 l 21 14 b 21 13.73 20.89 13.48 20.7 13.29 b 20.51 13.1 20.26 13 20 13",
    down="m 18.88 6.88 l 12 13.75 l 5.12 6.88 l 3 9 l 12 18 l 21 9",
    exit="m 3.29 3.29 b 3.11 3.46 3.01 3.7 3 3.94 b 2.98 4.19 3.06 4.43 3.22 4.63 l 3.29 4.7 l 7.58 8.99 l 5 8.99 b 4.73 8.99 4.48 9.1 4.29 9.29 b 4.1 9.47 4 9.73 4 9.99 b 4 10.26 4.1 10.51 4.29 10.7 b 4.48 10.89 4.73 10.99 5 10.99 l 11 10.99 l 11 4.99 b 11 4.73 10.89 4.47 10.7 4.29 b 10.51 4.1 10.26 3.99 10 3.99 b 9.73 3.99 9.48 4.1 9.29 4.29 b 9.1 4.47 9 4.73 9 4.99 l 9 7.58 l 4.7 3.29 l 4.63 3.22 b 4.43 3.06 4.19 2.98 3.94 3 b 3.7 3.01 3.46 3.11 3.29 3.29 m 19 13 l 13 13 l 13 19 b 13 19.26 13.1 19.51 13.29 19.7 b 13.48 19.89 13.73 20 14 20 b 14.26 20 14.51 19.89 14.7 19.7 b 14.89 19.51 15 19.26 15 19 l 15 16.41 l 19.29 20.7 l 19.36 20.77 b 19.56 20.92 19.8 21 20.04 20.99 b 20.29 20.98 20.52 20.87 20.7 20.7 b 20.87 20.52 20.98 20.29 20.99 20.04 b 21 19.8 20.92 19.56 20.77 19.36 l 20.7 19.29 l 16.41 15 l 19 15 b 19.26 15 19.51 14.89 19.7 14.7 b 19.89 14.51 20 14.26 20 14 b 20 13.73 19.89 13.48 19.7 13.29 b 19.51 13.1 19.26 13 19 13",
    gear="m 12.84 1 l 11.15 1 b 10.72 0.99 10.3 1.14 9.95 1.4 b 9.6 1.66 9.35 2.02 9.23 2.44 l 9.19 2.61 b 9.11 3 8.96 3.38 8.73 3.71 b 8.51 4.04 8.22 4.33 7.89 4.55 l 7.75 4.64 b 7.37 4.85 6.96 4.98 6.53 5.02 b 6.11 5.06 5.68 5.01 5.27 4.87 b 4.86 4.73 4.42 4.73 4 4.86 b 3.59 5 3.23 5.26 2.99 5.62 l 2.89 5.77 l 2.05 7.23 b 1.82 7.63 1.73 8.1 1.81 8.55 b 1.88 9.01 2.12 9.43 2.47 9.73 l 2.58 9.84 b 3.15 10.39 3.5 11.15 3.5 12 l 3.49 12.16 b 3.47 12.56 3.37 12.95 3.19 13.31 b 3.01 13.67 2.77 13.99 2.47 14.26 b 2.12 14.56 1.88 14.98 1.81 15.43 b 1.73 15.89 1.82 16.36 2.05 16.76 l 2.89 18.22 l 2.99 18.37 b 3.24 18.73 3.59 18.99 4.01 19.13 b 4.42 19.26 4.86 19.26 5.27 19.12 l 5.42 19.07 b 5.81 18.96 6.21 18.93 6.61 18.98 b 7.01 19.03 7.4 19.15 7.75 19.36 l 7.89 19.44 b 8.22 19.66 8.51 19.95 8.73 20.28 b 8.96 20.61 9.11 20.99 9.19 21.38 b 9.28 21.84 9.52 22.24 9.88 22.54 b 10.24 22.83 10.69 23 11.15 23 l 12.84 23 b 13.3 23 13.75 22.83 14.11 22.54 b 14.47 22.24 14.71 21.84 14.8 21.38 b 14.89 20.96 15.06 20.56 15.31 20.21 b 15.55 19.86 15.88 19.57 16.25 19.36 l 16.39 19.28 b 16.75 19.1 17.14 18.99 17.54 18.96 b 17.94 18.94 18.34 18.99 18.72 19.12 l 18.89 19.17 b 19.31 19.27 19.75 19.24 20.15 19.07 b 20.55 18.9 20.88 18.6 21.1 18.23 l 21.95 16.76 b 22.18 16.36 22.26 15.89 22.19 15.43 b 22.11 14.98 21.88 14.56 21.53 14.26 b 21.23 13.99 20.98 13.67 20.8 13.31 b 20.63 12.95 20.52 12.56 20.5 12.16 l 20.5 12 b 20.5 11.57 20.59 11.14 20.77 10.75 b 20.94 10.36 21.2 10.01 21.53 9.73 b 21.88 9.43 22.11 9.01 22.19 8.55 b 22.26 8.1 22.18 7.63 21.95 7.23 l 21.1 5.76 b 20.88 5.39 20.55 5.09 20.15 4.92 b 19.76 4.75 19.31 4.72 18.89 4.82 l 18.72 4.87 b 18.34 5 17.94 5.05 17.54 5.03 b 17.14 5 16.75 4.89 16.4 4.71 l 16.25 4.63 b 15.88 4.42 15.56 4.13 15.31 3.78 b 15.06 3.43 14.89 3.03 14.8 2.61 b 14.71 2.15 14.47 1.74 14.11 1.45 b 13.75 1.16 13.3 0.99 12.84 1 m 11.15 3 l 12.84 3 b 12.98 3.7 13.26 4.36 13.68 4.94 b 14.09 5.52 14.63 6.01 15.25 6.37 b 15.87 6.72 16.55 6.94 17.26 7.01 b 17.97 7.08 18.69 6.99 19.37 6.76 l 20.21 8.23 b 19.67 8.69 19.24 9.27 18.94 9.92 b 18.65 10.57 18.5 11.28 18.5 12 b 18.5 12.71 18.65 13.42 18.95 14.07 b 19.24 14.72 19.67 15.29 20.21 15.76 l 19.37 17.23 b 18.69 16.99 17.97 16.91 17.26 16.98 b 16.55 17.05 15.86 17.27 15.25 17.63 b 14.63 17.98 14.09 18.47 13.68 19.05 b 13.26 19.63 12.98 20.29 12.84 21 l 11.15 21 b 11.01 20.29 10.73 19.63 10.31 19.05 b 9.9 18.47 9.36 17.98 8.75 17.62 b 8.13 17.27 7.44 17.05 6.73 16.98 b 6.02 16.91 5.3 16.99 4.62 17.23 l 3.78 15.76 b 4.32 15.29 4.75 14.71 5.05 14.06 b 5.34 13.41 5.49 12.71 5.5 12 b 5.5 11.28 5.34 10.57 5.05 9.92 b 4.75 9.27 4.32 8.69 3.78 8.23 l 4.62 6.76 b 5.3 7 6.02 7.08 6.73 7.01 b 7.44 6.94 8.13 6.72 8.75 6.37 b 9.36 6.01 9.9 5.52 10.31 4.94 b 10.73 4.36 11.01 3.7 11.15 3 m 12 8 b 10.94 8 9.92 8.42 9.17 9.17 b 8.42 9.92 8 10.93 8 12 b 8 13.06 8.42 14.07 9.17 14.82 b 9.92 15.57 10.94 16 12 16 b 13.06 16 14.08 15.57 14.83 14.82 b 15.58 14.07 16 13.06 16 12 b 16 10.93 15.58 9.92 14.83 9.17 b 14.08 8.42 13.06 8 12 8 m 12 10 l 12 10 l 12.2 10.01 b 12.69 10.06 13.15 10.29 13.48 10.65 b 13.81 11.02 14 11.5 14 12 l 13.99 12.2 b 13.95 12.58 13.8 12.95 13.55 13.25 b 13.31 13.55 12.98 13.78 12.62 13.9 b 12.25 14.02 11.85 14.03 11.48 13.93 b 11.11 13.83 10.77 13.62 10.51 13.34 b 10.25 13.05 10.08 12.69 10.02 12.31 b 9.96 11.93 10.01 11.54 10.17 11.18 b 10.32 10.83 10.58 10.53 10.91 10.32 b 11.23 10.11 11.61 10 12 10",
    check="m 8.32 16.48 l 3.49 11.66 l 1.88 13.26 l 8.32 19.7 l 22.12 5.91 l 20.51 4.3",
    loop="m 7 7 l 17 7 l 17 10 l 21 6 l 17 2 l 17 5 l 5 5 l 5 11 l 7 11 l 7 7 m 17 17 l 7 17 l 7 14 l 3 18 l 7 22 l 7 19 l 19 19 l 19 13 l 17 13 l 17 17 m 13 15 l 13 9 l 12 9 l 10 10 l 10 11 l 11.5 11 l 11.5 15 l 13 15",
    list="m 15.01 13.22 l 15.01 20.5 l 21.03 16.86 l 15.01 13.23 l 15.01 13.23 m 2.97 13.22 l 12.6 13.22 l 12.6 15.64 l 2.97 15.64 l 2.97 13.22 l 2.97 13.22 m 2.97 3.5 l 17.43 3.5 l 17.43 5.92 l 2.97 5.92 l 2.97 3.5 l 2.97 3.5 m 2.97 8.36 l 17.43 8.36 l 17.43 10.78 l 2.97 10.78 l 2.97 8.36 l 2.97 8.36",
    share="m 10 3.16 l 10 7.51 b 4.57 7.73 1.73 11.26 1.12 18.71 b 1.08 19.2 1.05 19.68 1.03 20.17 l 1.02 20.57 b 1.01 21.04 1.6 21.25 1.9 20.89 b 2.2 20.52 2.51 20.16 2.83 19.8 l 3.07 19.53 b 4.86 17.56 6.07 16.85 8 16.61 b 8.66 16.54 9.33 16.5 10 16.5 l 10 20.85 b 10 21.24 10.23 21.59 10.58 21.75 b 10.93 21.92 11.35 21.86 11.65 21.61 l 21.45 13.31 l 23 12 l 21.45 10.69 l 11.65 2.4 b 11.35 2.14 10.93 2.09 10.58 2.25 b 10.23 2.41 10 2.77 10 3.16 m 12 9.43 l 12 9.43 l 12 5.31 l 19.9 12 l 12 18.69 l 12 14.48 l 9.98 14.5 b 8.04 14.52 6.39 14.67 4.78 15.52 b 4.3 15.78 3.85 16.08 3.43 16.42 b 3.79 14.47 4.35 13.03 5.06 11.99 b 6.12 10.45 7.67 9.61 10.08 9.51 l 12 9.43",
    text="m 14 2 l 6 2 b 4.9 2 4 2.9 4 4 l 4 20 b 4 21.1 4.9 22 6 22 l 18 22 b 19.1 22 20 21.1 20 20 l 20 8 l 14 2 m 16 18 l 8 18 l 8 16 l 16 16 l 16 18 m 16 14 l 8 14 l 8 12 l 16 12 l 16 14 m 13 9 l 13 3.5 l 18.5 9 l 13 9",
    speed="m 12 1 b 13.44 1 14.87 1.28 16.21 1.83 b 17.49 2.36 18.66 3.13 19.66 4.1 l 17.85 5.15 b 15.18 2.87 11.42 2.34 8.23 3.82 b 5.04 5.29 3 8.49 3 12 b 3 16.97 7.03 21 12 21 b 16.97 21 21 16.97 21 12 l 20.99 11.56 b 20.97 11.16 20.92 10.76 20.85 10.36 l 22.66 9.31 b 23.55 12.85 22.63 16.61 20.19 19.33 b 17.76 22.06 14.13 23.39 10.51 22.9 b 4.77 22.12 0.62 17.03 1.02 11.25 b 1.41 5.48 6.21 0.99 12 1 m 19.08 7.25 l 11.12 10.5 b 10.5 10.76 10.09 11.36 10.06 12.03 b 10.04 12.7 10.4 13.33 11 13.64 b 11.59 13.95 12.31 13.89 12.85 13.49 l 19.65 8.23 b 19.87 8.06 19.94 7.74 19.8 7.5 b 19.65 7.25 19.35 7.15 19.09 7.25",
    quality="m 9 3 b 8.11 2.99 7.25 3.29 6.54 3.83 b 5.84 4.38 5.34 5.14 5.12 6 l 3 6 b 2.73 6 2.48 6.1 2.29 6.29 b 2.1 6.48 2 6.73 2 7 b 2 7.26 2.1 7.51 2.29 7.7 b 2.48 7.89 2.73 8 3 8 l 5.12 8 b 5.34 8.85 5.84 9.61 6.55 10.16 b 7.25 10.7 8.11 10.99 9 10.99 b 9.88 10.99 10.74 10.7 11.44 10.16 b 12.15 9.61 12.65 8.85 12.87 8 l 21 8 b 21.26 8 21.51 7.89 21.7 7.7 b 21.89 7.51 22 7.26 22 7 b 22 6.73 21.89 6.48 21.7 6.29 b 21.51 6.1 21.26 6 21 6 l 12.87 6 b 12.65 5.14 12.15 4.38 11.45 3.83 b 10.74 3.29 9.88 2.99 9 3 m 9 5 b 9.53 5 10.03 5.21 10.41 5.58 b 10.78 5.96 11 6.46 11 7 b 11 7.53 10.78 8.03 10.41 8.41 b 10.03 8.78 9.53 9 9 9 b 8.46 9 7.96 8.78 7.58 8.41 b 7.21 8.03 7 7.53 7 7 b 7 6.46 7.21 5.96 7.58 5.58 b 7.96 5.21 8.46 5 9 5 m 15 13 b 14.11 12.99 13.25 13.29 12.54 13.83 b 11.84 14.38 11.34 15.14 11.12 16 l 3 16 b 2.73 16 2.48 16.1 2.29 16.29 b 2.1 16.48 2 16.73 2 17 b 2 17.26 2.1 17.51 2.29 17.7 b 2.48 17.89 2.73 18 3 18 l 11.12 18 b 11.34 18.85 11.84 19.61 12.55 20.16 b 13.25 20.7 14.11 20.99 15 20.99 b 15.88 20.99 16.74 20.7 17.44 20.16 b 18.15 19.61 18.65 18.85 18.87 18 l 21 18 b 21.26 18 21.51 17.89 21.7 17.7 b 21.89 17.51 22 17.26 22 17 b 22 16.73 21.89 16.48 21.7 16.29 b 21.51 16.1 21.26 16 21 16 l 18.87 16 b 18.65 15.14 18.15 14.38 17.45 13.83 b 16.74 13.29 15.88 12.99 15 13 m 15 15 b 15.53 15 16.03 15.21 16.41 15.58 b 16.78 15.96 17 16.46 17 17 b 17 17.53 16.78 18.03 16.41 18.41 b 16.03 18.78 15.53 19 15 19 b 14.46 19 13.96 18.78 13.58 18.41 b 13.21 18.03 13 17.53 13 17 b 13 16.46 13.21 15.96 13.58 15.58 b 13.96 15.21 14.46 15 15 15",
    replay="m 12 6.9 l 12 3.5 l 7.75 7.75 l 12 12 l 12 8.6 b 14.8 8.6 17.1 10.89 17.1 13.7 b 17.1 16.5 14.8 18.8 12 18.8 b 9.19 18.8 6.9 16.5 6.9 13.7 l 5.2 13.7 b 5.2 17.44 8.26 20.5 12 20.5 b 15.74 20.5 18.8 17.44 18.8 13.7 b 18.8 9.96 15.74 6.9 12 6.9",
    -- Local drag handle
    grip="m 5 21 l 21 5 l 23 7 l 7 23 m 12 21 l 21 12 l 23 14 l 14 23 m 18 21 l 21 18 l 23 20 l 20 23",
    more="m 6 10 b 4.9 10 4 10.9 4 12 b 4 13.1 4.9 14 6 14 b 7.1 14 8 13.1 8 12 b 8 10.9 7.1 10 6 10 m 18 10 b 16.9 10 16 10.9 16 12 b 16 13.1 16.9 14 18 14 b 19.1 14 20 13.1 20 12 b 20 10.9 19.1 10 18 10 m 12 10 b 10.9 10 10 10.9 10 12 b 10 13.1 10.9 14 12 14 b 13.1 14 14 13.1 14 12 b 14 10.9 13.1 10 12 10",
}
local frame="m 3 3 l 21 3 b 23 3 24 4 24 6 l 24 18 b 24 20 23 21 21 21 l 3 21 b 1 21 0 20 0 18 l 0 6 b 0 4 1 3 3 3 m 3 5 b 2 5 2 5 2 6 l 2 18 b 2 19 2 19 3 19 l 21 19 b 22 19 22 19 22 18 l 22 6 b 22 5 22 5 21 5"
paths.pip="m 1 6 b 1 4.9 1.9 4 3 4 l 21 4 b 22.1 4 23 4.9 23 6 l 23 18 b 23 19.1 22.1 20 21 20 l 3 20 b 1.9 20 1 19.1 1 18 l 1 6 m 3 6 l 3 18 l 21 18 l 21 6 l 3 6 m 19 12 l 13 12 l 13 16 l 19 16 l 19 12"
paths.pipExit="m 3.5 20 b 3.1 20 2.75 19.85 2.45 19.55 b 2.15 19.25 2 18.9 2 18.5 l 2 11 l 3.5 11 l 3.5 18.5 l 20.5 18.5 l 20.5 5.5 l 11 5.5 l 11 4 l 20.5 4 b 20.9 4 21.25 4.15 21.55 4.45 b 21.85 4.75 22 5.1 22 5.5 l 22 18.5 b 22 18.9 21.85 19.25 21.55 19.55 b 21.25 19.85 20.9 20 20.5 20 l 3.5 20 m 17.425 16.5 l 18.5 15.425 l 14.725 11.675 l 17.675 11.675 l 17.675 10.175 l 12.175 10.175 l 12.175 15.675 l 13.675 15.675 l 13.675 12.75 l 17.425 16.5 m 2 9.5 l 2 4 l 9.5 4 l 9.5 9.5 l 2 9.5"
paths.screen=frame
paths.ambient="m 12 0.5 b 11.73 0.5 11.48 0.6 11.29 0.79 b 11.1 0.98 11 1.23 11 1.5 l 11 3.5 b 11 3.76 11.1 4.01 11.29 4.2 b 11.48 4.39 11.73 4.5 12 4.5 b 12.26 4.5 12.51 4.39 12.7 4.2 b 12.89 4.01 13 3.76 13 3.5 l 13 1.5 b 13 1.23 12.89 0.98 12.7 0.79 b 12.51 0.6 12.26 0.5 12 0.5 m 3.79 1.29 b 3.61 1.46 3.51 1.7 3.5 1.94 b 3.48 2.19 3.56 2.43 3.72 2.63 l 3.79 2.7 l 5.29 4.2 l 5.37 4.27 b 5.56 4.42 5.8 4.5 6.04 4.49 b 6.29 4.47 6.52 4.37 6.7 4.2 b 6.87 4.02 6.97 3.79 6.99 3.54 b 7 3.3 6.92 3.06 6.77 2.86 l 6.7 2.79 l 5.2 1.29 l 5.13 1.22 b 4.93 1.06 4.69 0.98 4.44 1 b 4.2 1.01 3.96 1.11 3.79 1.29 m 18.86 1.22 l 18.79 1.29 l 17.29 2.79 l 17.22 2.86 b 17.07 3.06 16.99 3.3 17 3.54 b 17.01 3.79 17.12 4.02 17.29 4.2 b 17.47 4.37 17.7 4.48 17.95 4.49 b 18.19 4.5 18.43 4.42 18.63 4.27 l 18.7 4.2 l 20.2 2.7 l 20.27 2.63 b 20.42 2.43 20.5 2.19 20.49 1.95 b 20.48 1.7 20.37 1.47 20.2 1.29 b 20.02 1.12 19.79 1.01 19.54 1 b 19.3 0.99 19.06 1.07 18.86 1.22 m 19.2 6.01 l 19 6 l 5 6 l 4.79 6.01 b 4.3 6.06 3.84 6.29 3.51 6.65 b 3.18 7.02 2.99 7.5 3 8 l 3 16 l 3.01 16.2 b 3.05 16.66 3.26 17.08 3.58 17.41 b 3.91 17.73 4.33 17.94 4.79 17.99 l 5 18 l 19 18 l 19.2 17.98 b 19.66 17.94 20.08 17.73 20.41 17.41 b 20.73 17.08 20.94 16.66 20.99 16.2 l 21 16 l 21 8 b 20.99 7.5 20.81 7.02 20.48 6.66 b 20.15 6.29 19.69 6.06 19.2 6.01 m 5 16 l 5 8 l 19 8 l 19 16 l 5 16 m 17.29 19.79 b 17.11 19.96 17.01 20.2 17 20.44 b 16.98 20.69 17.06 20.93 17.22 21.13 l 17.29 21.2 l 18.79 22.7 l 18.86 22.77 b 19.06 22.92 19.3 23 19.54 22.99 b 19.79 22.98 20.02 22.87 20.2 22.7 b 20.37 22.52 20.48 22.29 20.49 22.04 b 20.5 21.8 20.42 21.56 20.27 21.36 l 20.2 21.29 l 18.7 19.79 l 18.63 19.72 b 18.43 19.56 18.19 19.48 17.94 19.5 b 17.7 19.51 17.46 19.61 17.29 19.79 m 5.37 19.72 l 5.29 19.79 l 3.79 21.29 l 3.72 21.36 b 3.57 21.56 3.49 21.8 3.5 22.04 b 3.51 22.29 3.62 22.52 3.79 22.7 b 3.97 22.87 4.2 22.98 4.45 22.99 b 4.69 23 4.93 22.92 5.13 22.77 l 5.2 22.7 l 6.7 21.2 l 6.77 21.13 b 6.92 20.93 7 20.69 6.99 20.45 b 6.97 20.2 6.87 19.97 6.7 19.79 b 6.52 19.62 6.29 19.52 6.04 19.5 b 5.8 19.49 5.56 19.57 5.37 19.72 m 12 19.5 b 11.73 19.5 11.48 19.6 11.29 19.79 b 11.1 19.98 11 20.23 11 20.5 l 11 22.5 b 11 22.76 11.1 23.01 11.29 23.2 b 11.48 23.39 11.73 23.5 12 23.5 b 12.26 23.5 12.51 23.39 12.7 23.2 b 12.89 23.01 13 22.76 13 22.5 l 13 20.5 b 13 20.23 12.89 19.98 12.7 19.79 b 12.51 19.6 12.26 19.5 12 19.5"
paths.theater="m 21.2 3.01 l 21 3 l 3 3 l 2.79 3.01 b 2.3 3.06 1.84 3.29 1.51 3.65 b 1.18 4.02 0.99 4.5 1 5 l 1 19 l 1.01 19.2 b 1.05 19.66 1.26 20.08 1.58 20.41 b 1.91 20.73 2.33 20.94 2.79 20.99 l 3 21 l 21 21 l 21.2 20.98 b 21.66 20.94 22.08 20.73 22.41 20.41 b 22.73 20.08 22.94 19.66 22.99 19.2 l 23 19 l 23 5 b 23 4.5 22.81 4.02 22.48 3.65 b 22.15 3.29 21.69 3.06 21.2 3.01 m 3 15 l 3 5 l 21 5 l 21 15 l 3 15 m 16.87 6.72 l 16.86 6.72 l 16.79 6.79 l 13.58 10 l 16.79 13.2 b 16.88 13.3 16.99 13.37 17.11 13.43 b 17.23 13.48 17.37 13.51 17.5 13.51 b 17.63 13.51 17.76 13.48 17.89 13.43 b 18.01 13.38 18.12 13.31 18.21 13.21 b 18.31 13.12 18.38 13.01 18.43 12.89 b 18.48 12.76 18.51 12.63 18.51 12.5 b 18.51 12.37 18.48 12.23 18.43 12.11 b 18.37 11.99 18.3 11.88 18.2 11.79 l 16.41 10 l 18.2 8.2 l 18.27 8.13 b 18.42 7.93 18.5 7.69 18.49 7.45 b 18.47 7.2 18.37 6.97 18.2 6.79 b 18.02 6.62 17.79 6.52 17.55 6.5 b 17.3 6.49 17.06 6.57 16.87 6.72 m 5.79 6.79 b 5.6 6.98 5.5 7.23 5.5 7.5 b 5.5 7.76 5.6 8.01 5.79 8.2 l 7.58 10 l 5.79 11.79 l 5.72 11.86 b 5.57 12.06 5.49 12.3 5.5 12.54 b 5.51 12.79 5.62 13.02 5.79 13.2 b 5.97 13.37 6.2 13.48 6.45 13.49 b 6.69 13.5 6.93 13.42 7.13 13.27 l 7.2 13.2 l 10.41 10 l 7.2 6.79 b 7.01 6.6 6.76 6.5 6.5 6.5 b 6.23 6.5 5.98 6.6 5.79 6.79 m 3 19 l 3 17 l 21 17 l 21 19 l 3 19"
paths.camera="m 1 6 l 6 6 8 3 16 3 18 6 23 6 23 21 1 21 m 3 8 l 3 19 21 19 21 8 17 8 15 5 9 5 7 8 m 12 8 b 19 8 19 18 12 18 5 18 5 8 12 8 m 12 10 b 8 10 8 16 12 16 16 16 16 10 12 10"
paths.cc="m 21.2 3.01 l 21 3 l 3 3 l 2.79 3.01 b 2.3 3.06 1.84 3.29 1.51 3.65 b 1.18 4.02 0.99 4.5 1 5 l 1 19 l 1.01 19.2 b 1.05 19.66 1.26 20.08 1.58 20.41 b 1.91 20.73 2.33 20.94 2.79 20.99 l 3 21 l 21 21 l 21.2 20.98 b 21.66 20.94 22.08 20.73 22.41 20.41 b 22.73 20.08 22.94 19.66 22.99 19.2 l 23 19 l 23 5 b 23 4.5 22.81 4.02 22.48 3.65 b 22.15 3.29 21.69 3.06 21.2 3.01 m 3 19 l 3 5 l 21 5 l 21 19 l 3 19 m 8 11 l 6 11 b 5.73 11 5.48 11.1 5.29 11.29 b 5.1 11.48 5 11.73 5 12 b 5 12.26 5.1 12.51 5.29 12.7 b 5.48 12.89 5.73 13 6 13 l 8 13 b 8.26 13 8.51 12.89 8.7 12.7 b 8.89 12.51 9 12.26 9 12 b 9 11.73 8.89 11.48 8.7 11.29 b 8.51 11.1 8.26 11 8 11 m 18 11 l 12 11 b 11.73 11 11.48 11.1 11.29 11.29 b 11.1 11.48 11 11.73 11 12 b 11 12.26 11.1 12.51 11.29 12.7 b 11.48 12.89 11.73 13 12 13 l 18 13 b 18.26 13 18.51 12.89 18.7 12.7 b 18.89 12.51 19 12.26 19 12 b 19 11.73 18.89 11.48 18.7 11.29 b 18.51 11.1 18.26 11 18 11 m 18 15 l 16 15 b 15.73 15 15.48 15.1 15.29 15.29 b 15.1 15.48 15 15.73 15 16 b 15 16.26 15.1 16.51 15.29 16.7 b 15.48 16.89 15.73 17 16 17 l 18 17 b 18.26 17 18.51 16.89 18.7 16.7 b 18.89 16.51 19 16.26 19 16 b 19 15.73 18.89 15.48 18.7 15.29 b 18.51 15.1 18.26 15 18 15 m 12 15 l 6 15 b 5.73 15 5.48 15.1 5.29 15.29 b 5.1 15.48 5 15.73 5 16 b 5 16.26 5.1 16.51 5.29 16.7 b 5.48 16.89 5.73 17 6 17 l 12 17 b 12.26 17 12.51 16.89 12.7 16.7 b 12.89 16.51 13 16.26 13 16 b 13 15.73 12.89 15.48 12.7 15.29 b 12.51 15.1 12.26 15 12 15"
paths.info="m 11 17 l 13 17 l 13 11 l 11 11 l 11 17 m 12 2 b 6.48 2 2 6.48 2 12 b 2 17.52 6.48 22 12 22 b 17.52 22 22 17.52 22 12 b 22 6.48 17.52 2 12 2 m 12 20 b 7.59 20 4 16.41 4 12 b 4 7.59 7.59 4 12 4 b 16.41 4 20 7.59 20 12 b 20 16.41 16.41 20 12 20 m 11 9 l 13 9 l 13 7 l 11 7 l 11 9"
paths.resolution="m 18 12 b 17.45 12 17 12.45 17 13 l 17 15 l 15 15 b 14.45 15 14 15.45 14 16 b 14 16.55 14.45 17 15 17 l 18 17 b 18.55 17 19 16.55 19 16 l 19 13 b 19 12.45 18.55 12 18 12 m 7 9 l 9 9 b 9.55 9 10 8.55 10 8 b 10 7.45 9.55 7 9 7 l 6 7 b 5.45 7 5 7.45 5 8 l 5 11 b 5 11.55 5.45 12 6 12 b 6.55 12 7 11.55 7 11 l 7 9 m 21 3 l 3 3 b 1.9 3 1 3.9 1 5 l 1 19 b 1 20.1 1.9 21 3 21 l 21 21 b 22.1 21 23 20.1 23 19 l 23 5 b 23 3.9 22.1 3 21 3 m 20 19.01 l 4 19.01 b 3.45 19.01 3 18.56 3 18.01 l 3 5.99 b 3 5.44 3.45 4.99 4 4.99 l 20 4.99 b 20.55 4.99 21 5.44 21 5.99 l 21 18.01 b 21 18.56 20.55 19.01 20 19.01"
paths.codec="m 14 9 l 10 9 b 9.45 9 9 9.45 9 10 l 9 14 b 9 14.55 9.45 15 10 15 l 14 15 b 14.55 15 15 14.55 15 14 l 15 10 b 15 9.45 14.55 9 14 9 m 13 13 l 11 13 l 11 11 l 13 11 l 13 13 m 21 10 b 21 9.45 20.55 9 20 9 l 19 9 l 19 7 b 19 5.9 18.1 5 17 5 l 15 5 l 15 4 b 15 3.45 14.55 3 14 3 b 13.45 3 13 3.45 13 4 l 13 5 l 11 5 l 11 4 b 11 3.45 10.55 3 10 3 b 9.45 3 9 3.45 9 4 l 9 5 l 7 5 b 5.9 5 5 5.9 5 7 l 5 9 l 4 9 b 3.45 9 3 9.45 3 10 b 3 10.55 3.45 11 4 11 l 5 11 l 5 13 l 4 13 b 3.45 13 3 13.45 3 14 b 3 14.55 3.45 15 4 15 l 5 15 l 5 17 b 5 18.1 5.9 19 7 19 l 9 19 l 9 20 b 9 20.55 9.45 21 10 21 b 10.55 21 11 20.55 11 20 l 11 19 l 13 19 l 13 20 b 13 20.55 13.45 21 14 21 b 14.55 21 15 20.55 15 20 l 15 19 l 17 19 b 18.1 19 19 18.1 19 17 l 19 15 l 20 15 b 20.55 15 21 14.55 21 14 b 21 13.45 20.55 13 20 13 l 19 13 l 19 11 l 20 11 b 20.55 11 21 10.55 21 10 m 16 17 l 8 17 b 7.45 17 7 16.55 7 16 l 7 8 b 7 7.45 7.45 7 8 7 l 16 7 b 16.55 7 17 7.45 17 8 l 17 16 b 17 16.55 16.55 17 16 17"
paths.hdr="m 20 8.69 l 20 6 b 20 4.9 19.1 4 18 4 l 15.31 4 l 13.41 2.1 b 12.63 1.32 11.36 1.32 10.58 2.1 l 8.69 4 l 6 4 b 4.9 4 4 4.9 4 6 l 4 8.69 l 2.1 10.59 b 1.32 11.37 1.32 12.64 2.1 13.42 l 4 15.32 l 4 18 b 4 19.1 4.9 20 6 20 l 8.69 20 l 10.59 21.9 b 11.37 22.68 12.64 22.68 13.42 21.9 l 15.32 20 l 18 20 b 19.1 20 20 19.1 20 18 l 20 15.31 l 21.9 13.41 b 22.68 12.63 22.68 11.36 21.9 10.58 l 20 8.69 m 12 18 b 8.69 18 6 15.31 6 12 b 6 8.69 8.69 6 12 6 b 15.31 6 18 8.69 18 12 b 18 15.31 15.31 18 12 18 m 12 8 b 9.79 8 8 9.79 8 12 b 8 14.21 9.79 16 12 16 b 14.21 16 16 14.21 16 12 b 16 9.79 14.21 8 12 8"
paths.depth="m 12 22 b 17.52 22 22 17.52 22 12 b 22 6.48 17.52 2 12 2 b 6.48 2 2 6.48 2 12 b 2 17.52 6.48 22 12 22 m 13 4.07 b 16.94 4.56 20 7.92 20 12 b 20 16.08 16.95 19.44 13 19.93 l 13 4.07"
local function icon(name,x,y,d,c,a,angle)
    if name=="volume" or name=="muted" then
        icon("speaker",x,y,d,c,a)
        name=name=="muted" and "mute" or "wave"
    end
    if not paths[name] then return end
    events[#events+1]=fmt("{\\an7\\pos(%.2f,%.2f)\\org(%.2f,%.2f)\\frz%.2f\\bord0\\shad0\\fscx%.2f\\fscy%.2f%s\\p1}%s{\\p0}",
        x-d/2,y-d/2,x,y,angle or 0,d*100/24,d*100/24,color(c,a),paths[name])
end


-- Seek frames use numeric keys. Playlist covers use normalized file paths.
local thumbs={cache={},active={},wanted={},failed={},serial=0}
local coverW,coverH=480,270
local decoder=windows and mp.command_native({"expand-path","~~exe_dir/mpv.exe"}) or "mpv"
local script=debug and debug.getinfo(1,"S").source:match("^@(.+)$")
if script then script=mp.command_native({"normalize-path",script}) end
local function ticket()
    thumbs.serial=thumbs.serial+1
    return fmt("%d-%d-%d",utils.getpid(),floor(clock()*1000),thumbs.serial)
end
local function stopWorker()
    local worker=thumbs.worker
    thumbs.worker=nil
    if worker then mp.abort_async_command(worker.job) end
end
local function removeThumb(t)
    if t.path then os.remove(t.path) end
end
local function clearOverlay(id)
    cmd("overlay-remove",id)
    local previous=thumbs.active[id]
    if previous.sheet then removeThumb(previous.sheet) end
    thumbs.active[id]=nil
end
local function flushThumbs(keepCovers)
    for id in pairs(thumbs.active) do clearOverlay(id) end
    thumbs.active,thumbs.wanted={},{}
    stopWorker()
    if thumbs.job then mp.abort_async_command(thumbs.job.id) thumbs.job=nil end
    local retained={}
    for key,t in pairs(thumbs.cache) do
        if keepCovers and type(key)=="string" then retained[key]=t else removeThumb(t) end
    end
    thumbs.cache,thumbs.queue=retained,nil
    thumbs.hoverKey,thumbs.warmed=nil,nil
    thumbs.failed,thumbs.cold={},nil
end
-- mpv composites BGRA above ASS. Cut out a small rounded window for the
-- time label as well as the corners, once per decoded cover.
local function roundTile(path,w,h,badge)
    local file=io.open(path,"r+b")
    if not file then return end
    local r=round(min(w,h)*.06)
    local clear=string.rep("\0",r*4)
    for j=0,r-1 do
        local cut=round(r-math.sqrt(r*r-(r-j-.5)^2))
        if cut>0 then
            for _,row in ipairs({j,h-1-j}) do
                file:seek("set",row*w*4)
                file:write(clear:sub(1,cut*4))
                file:seek("set",((row+1)*w-cut)*4)
                file:write(clear:sub(1,cut*4))
            end
        end
    end
    local plainOffset=0
    if badge then
        -- The small Previous/Next tooltip needs the same cover without
        -- the badge. Keep it at a second offset to avoid decoding twice.
        file:seek("set",0)
        local plain=file:read(w*h*4)
        if plain and #plain==w*h*4 then
            file:seek("set",w*h*4)
            if file:write(plain) then plainOffset=w*h*4 end
        end
        local line=string.rep("\0",badge*4)
        for j=0,23 do
            local d=max(0,3.5-min(j,23-j))
            local cut=round(4-math.sqrt(16-d*d))
            file:seek("set",((h-32+j)*w+w-8-badge+cut)*4)
            file:write(line:sub(1,(badge-2*cut)*4))
        end
    end
    file:close()
    return plainOffset
end
local function frameKey(time)
    return clamp(round(time*2)/2,0,max(0,s.duration-.15))
end
local function preview(id,time,x,y,w,h,source)
    if not opts.thumbnails or not tmp or not (source or s.source) then return end
    local key=source or frameKey(time)
    if id==40 and not source and key~=thumbs.hoverKey then
        thumbs.hoverKey,thumbs.hoverSince=key,now
    end
    local display=key
    if id==40 and not source and not thumbs.cache[key] then
        local dist=clamp(s.duration/25,2,15)
        for k in pairs(thumbs.cache) do
            if type(k)=="number" and abs(k-key)<dist then display,dist=k,abs(k-key) end
        end
        -- Bridge short gaps while scrubbing, but never hold an unrelated
        -- picture indefinitely when the pointer stops.
        local last=thumbs.active[40]
        if display==key and last and type(last.key)=="number" and now-thumbs.hoverSince<.75 then
            display=last.key
        end
    end
    local t=thumbs.cache[display]
    thumbs.wanted[id]={key=display,target=key,x=round(x*scale),y=round(y*scale),w=round(w*scale),h=round(h*scale)}
    if t then t.used=now return true end
end
local function coverKey(item)
    local path=item and item.filename
    if not opts.thumbnails or not tmp or not path or item.cover==false then return end
    if item.cover==nil then
        -- Never probe URLs, pipes or network shares to populate the playlist.
        if path:find("://",1,true) or path:match("^[/\\][/\\]") or path=="-" then
            item.cover=false
            return
        end
        local info=utils.file_info(path)
        if not info or not info.is_file then item.cover=false return end
        item.cover=mp.command_native({"normalize-path",path})
    end
    return item.cover
end
local function storeFrame(key,path,w,h,duration,quick)
    local file=utils.file_info(path)
    if not file or file.size~=w*h*4 then os.remove(path) return false end
    local count,oldest=0,nil
    for k,t in pairs(thumbs.cache) do
        -- Background covers must not evict recently scrubbed timeline frames.
        if type(k)==type(key) then
            count=count+1
            if not oldest or t.used<thumbs.cache[oldest].used then oldest=k end
        end
    end
    if thumbs.cache[key] then
        removeThumb(thumbs.cache[key])
    elseif count>=32 and oldest then
        removeThumb(thumbs.cache[oldest])
        thumbs.cache[oldest]=nil
    end
    local stamp=duration and duration>0 and timecode(duration)
    local badge=stamp and round(select(2,fit(stamp,16)))+14
    local plainOffset=roundTile(path,w,h,badge)
    thumbs.cache[key]={path=path,w=w,h=h,used=clock(),stamp=stamp,badge=badge,plainOffset=plainOffset,quick=quick}
    s.refresh=0
    return true
end
local function previewSize()
    local w=round(clamp(opts.thumbnailSize,100,640))
    return w,round(w/clamp(num("video-out-params/aspect",16/9),.55,3))
end
local function decoderArgs()
    return {decoder,"--no-config","--no-load-scripts","--no-ytdl","--no-terminal","--no-osc",
        "--no-audio","--no-sub","--sub-auto=no","--audio-file-auto=no","--vd-lavc-threads=2",
        "--network-timeout=5"}
end
local function startWorker()
    if thumbs.worker or thumbs.cold or not script or not s.source or s.source:find("://",1,true) then return end
    local w,h=previewSize()
    local id=ticket()
    local worker={base=tempBase(id),w=w,h=h,last=now}
    thumbs.worker=worker
    local args=decoderArgs()
    for _,v in ipairs({"--vo=null","--pause","--keep-open=yes","--script="..script,
        "--vd-lavc-skiploopfilter=all","--vd-lavc-fast=yes",
        "--script-opts="..workerOption.."="..id,"--vf=scale="..w..":"..h..":flags=fast_bilinear,format=bgra","--",s.source}) do
        args[#args+1]=v
    end
    worker.job=mp.command_native_async({name="subprocess",args=args,playback_only=true},function()
        for _,ext in ipairs({".pending",".req",".part",".ready"}) do os.remove(worker.base..ext) end
        if thumbs.worker==worker then
            thumbs.worker=nil
            thumbs.cold=true
            mp.msg.verbose("Preview worker exited. Using single-frame decoder.")
        end
    end)
end
local function pollWorker()
    local worker=thumbs.worker
    if not worker then return end
    if not worker.key then
        if now-worker.last>10 then stopWorker() end
        return
    end
    local ready=worker.base..".ready"
    if utils.file_info(ready) then
        local path=tempBase(ticket())..".bgra"
        if os.rename(ready,path) and storeFrame(worker.key,path,worker.w,worker.h,nil,worker.quick) then
            worker.key,worker.last=nil,now
            return
        end
    elseif now-worker.last<3 then return end
    -- A slow or incompatible worker must not block future requests.
    thumbs.cold=true
    stopWorker()
end
local function requestFrame(key,quick)
    local worker=thumbs.worker
    if worker.key then return end
    local pending=worker.base..".pending"
    local req=io.open(pending,"w")
    if req then
        local written=req:write(tostring(key),"\n",quick and "quick" or "exact","\n")
        if not req:close() or not written then req=nil end
    end
    if req and os.rename(pending,worker.base..".req") then
        worker.key,worker.quick,worker.last=key,quick,now
    else
        thumbs.cold=true
        stopWorker()
    end
end
-- One-shot decodes are used for other playlist files, direct HTTP(S) URLs
-- and builds without screenshot-raw support. Failure is isolated per key.
local function decode(key,background)
    local cover=type(key)=="string"
    local path=tempBase(ticket())..".bgra"
    local w,h=previewSize()
    if cover then w,h=coverW,coverH end
    local cache=thumbs.cache
    local args=decoderArgs()
    if cover then
        args[#args+1]="--terminal=yes"
        args[#args+1]="--no-input-terminal"
        args[#args+1]="--no-msg-color"
        args[#args+1]="--term-playing-msg=layout-duration=${=duration}"
    end
    local filter=cover and fmt("lavfi=[scale=%d:%d:force_original_aspect_ratio=increase,crop=%d:%d,format=bgra]",w,h,w,h)
        or "scale="..w..":"..h..",format=bgra"
    for _,v in ipairs({"--frames=1",cover and "--hr-seek=no" or "--hr-seek=yes",
        "--start="..(cover and "10%" or key),"--vf="..filter,"--of=rawvideo","--ovc=rawvideo",
        "--o="..path,"--",cover and key or s.source}) do args[#args+1]=v end
    local job={key=key,background=background}
    thumbs.job=job
    job.id=mp.command_native_async({name="subprocess",args=args,playback_only=true,
        capture_stdout=cover,capture_stderr=cover},function(ok,res)
        if job.timeout then job.timeout:kill() end
        if thumbs.job==job then thumbs.job=nil end
        if cache~=thumbs.cache or job.cancelled then os.remove(path) return end
        local log=ok and cover and ((res.stdout or "")..(res.stderr or ""))
        local duration=log and tonumber(log:match("layout%-duration=([%d%.]+)") or "")
        if not ok or res.status~=0 or not storeFrame(key,path,w,h,duration) then
            os.remove(path)
            thumbs.failed[key]=true
            mp.msg.verbose("No preview for "..tostring(key))
        elseif cover then
            mp.msg.verbose("Playlist thumbnail cached")
        end
    end)
    if cover then
        job.timeout=mp.add_timeout(8,function()
            if thumbs.job==job then mp.abort_async_command(job.id) end
        end)
    end
end
local function gridColumns()
    return W>=880 and 3 or W>=545 and 2 or 1
end

-- Start with the current row, then look ahead and behind. Keep the
-- preload window smaller than the cache to allow for manual jumps.
local function preloadCovers()
    if not opts.preloadThumbnails or not opts.thumbnails or not tmp or #s.playlist<2
        or thumbs.job or (thumbs.worker and thumbs.worker.key) or native("seeking") then return end
    local cols=gridColumns()
    local row=s.panel=="playlist" and floor(s.offset) or floor(num("playlist-pos",0)/cols)
    local anchor=clamp(row*cols+1,1,#s.playlist)
    local q=thumbs.queue
    if not q or q.anchor~=anchor then
        q={anchor=anchor,next=1}
        local first=clamp(anchor-6,1,max(1,#s.playlist-23))
        for i=anchor,min(#s.playlist,first+23) do q[#q+1]=i end
        for i=anchor-1,first,-1 do q[#q+1]=i end
        -- Protect the overlap before inserting any new covers. Otherwise
        -- returning to an earlier row can evict the very next item in line.
        for _,i in ipairs(q) do
            local item=s.playlist[i]
            local tile=thumbs.cache[item.cover or item.filename]
            if tile then tile.used=now end
        end
        thumbs.queue=q
    end
    while q[q.next] do
        local key=coverKey(s.playlist[q[q.next]])
        q.next=q.next+1
        if key and not thumbs.cache[key] and not thumbs.failed[key] then
            decode(key,true)
            break
        end
    end
end
-- One bitmap keeps all columns moving together. Retain nearby rows in a
-- bounded file while the grid is open. Only changed rows need interleaving.
local function writeRow(sheet,slot,cells,first)
    local tiles={}
    for col=1,sheet.cols do
        local path=cells[first+col]
        if path then
            local file=io.open(path,"rb")
            if not file then return false end
            local pixels=file:read(coverW*coverH*4)
            file:close()
            if not pixels or #pixels~=coverW*coverH*4 then return false end
            tiles[col]=pixels
        end
    end
    local out=io.open(sheet.path,sheet.version==0 and "wb" or "r+b")
    if not out then return false end
    out:setvbuf("full",262144)
    local ok=out:seek("set",slot*sheet.pitch*sheet.w*4)~=nil
    local blank=string.rep("\0",coverW*4)
    local space=string.rep("\0",sheet.gap*4)
    local line={}
    for y=0,coverH-1 do
        local offset=y*coverW*4
        for col=1,sheet.cols do
            local tile=tiles[col]
            line[col]=tile and tile:sub(offset+1,offset+coverW*4) or blank
        end
        if not ok or not out:write(table.concat(line,space)) then ok=false break end
    end
    if not out:close() or not ok then return false end
    for col=1,sheet.cols do
        sheet.cells[slot*sheet.cols+col]=cells[first+col] or false
    end
    return true
end
-- Use idle frames to interleave one nearby row of already decoded covers.
-- No extra decodes or bitmap uploads are needed to warm the grid.
local function warmRow(sheet,slot,rows)
    local cols=sheet.cols
    local capacity=floor(32/cols)
    for distance=1,capacity do
        for _,index in ipairs({slot+rows-1+distance,slot-distance}) do
            local first=(sheet.base+index)*cols
            if index>=0 and index<capacity and first<#s.playlist and sheet.cells[index*cols+1]==nil then
                local cells={}
                for col=1,cols do
                    local item=s.playlist[first+col]
                    if not item then break end
                    local tile=thumbs.cache[item.cover or item.filename]
                    if not tile then break end
                    cells[col]=tile.path
                end
                if #cells==min(cols,#s.playlist-first) then
                    writeRow(sheet,index,cells,0)
                    return
                end
            end
        end
    end
end
local function queueSheet(cells,cols,row,x,y,w,h,gap,pitch,clipY)
    local dx,dy=round(gap*coverW/w),round(pitch*coverH/h)
    local rows=math.ceil(#cells/cols)
    -- Crop at both edges before sending the bitmap to mpv. A clipped row
    -- must move by the same number of screen pixels as its title and hitbox.
    local top=round(y*scale)
    local height=round(((rows-1)*pitch+h)*scale)
    local from=max(0,round(clipY*scale)-top)
    local to=min(height,round(H*scale)-top)
    if to<=from then return end
    local last=thumbs.active[41]
    local sheet=last and last.sheet
    -- Leave room for reverse scrolling and cap the file at 32 tiles plus
    -- gutters, regardless of the length of the playlist.
    if not sheet or sheet.cols~=cols or sheet.gap~=dx or sheet.pitch~=dy
        or row<sheet.base or (row+rows-sheet.base)*cols>32 then
        local base=max(0,min(row-3,math.ceil(#s.playlist/cols)-floor(32/cols)))
        sheet={path=tempBase(ticket())..".grid",base=base,cells={},version=0,
            cols=cols,w=cols*coverW+(cols-1)*dx,gap=dx,pitch=dy}
    end
    local slot=row-sheet.base
    for r=0,rows-1 do
        for col=1,cols do
            if sheet.cells[(slot+r)*cols+col]~=(cells[r*cols+col] or false) then
                if not writeRow(sheet,slot+r,cells,r*cols) then
                    if not last or last.sheet~=sheet then removeThumb(sheet) end
                    return
                end
                sheet.version=sheet.version+1
                break
            end
        end
    end
    if opts.preloadThumbnails and s.grid==1 and s.gridScroll==s.offset and not s.drag
        and last and last.sheet==sheet and last.version==sheet.version then
        warmRow(sheet,slot,rows)
    end
    local pixels=(rows-1)*dy+coverH
    local cut=min(pixels-1,round(from*pixels/height))
    thumbs.wanted[41]={sheet=sheet,version=sheet.version,x=round(x*scale),y=top+from,
        offset=(slot*dy+cut)*sheet.w*4,lines=max(1,round(to*pixels/height)-cut),
        w=round((cols*w+(cols-1)*gap)*scale),h=to-from}
end
local function syncThumbs()
    for id=40,60 do
        local req=thumbs.wanted[id]
        local t=req and (req.sheet or thumbs.cache[req.key])
        local last=thumbs.active[id]
        if t then
            if not last or last.path~=t.path or last.x~=req.x or last.y~=req.y
                or last.w~=req.w or last.h~=req.h or last.offset~=req.offset
                or last.lines~=req.lines or last.version~=req.version then
                local offset=req.offset or (id==40 and t.plainOffset) or 0
                if cmd("overlay-add",id,req.x,req.y,t.path,offset,"bgra",
                    t.w,req.lines or t.h,t.w*4,req.w,req.h) then
                    if last and last.sheet and last.sheet~=req.sheet then removeThumb(last.sheet) end
                    req.path=t.path
                    thumbs.active[id]=req
                elseif req.sheet and (not last or last.sheet~=req.sheet) then
                    removeThumb(req.sheet)
                end
            end
        elseif last then clearOverlay(id) end
        if req and not req.sheet then
            local cached=thumbs.cache[req.target]
            local refine=cached and cached.quick and now-thumbs.hoverSince>=.14
            if (not cached or refine) and not thumbs.failed[req.target] then
                if type(req.target)=="number" then startWorker() end
                if type(req.target)=="number" and thumbs.worker then
                    requestFrame(req.target,id==40 and not cached)
                elseif not thumbs.job then
                    decode(req.target)
                elseif id==40 and thumbs.job.background and thumbs.job.key~=req.target and not thumbs.job.cancelled then
                    -- Hover previews take priority over speculative work.
                    thumbs.job.cancelled=true
                    mp.abort_async_command(thumbs.job.id)
                    thumbs.queue=nil
                end
            end
        end
    end
end

local function formatBitrate(value)
    value=tonumber(value)
    if not value or value<=0 then return "—" end
    if value>=1000000 then return fmt("%.2f Mbps",value/1000000) end
    return fmt("%.0f kbps",value/1000)
end
local function formatBytes(value)
    value=tonumber(value)
    if not value or value<0 then return "—" end
    if value>=1073741824 then return fmt("%.2f GB",value/1073741824) end
    if value>=1048576 then return fmt("%.2f MB",value/1048576) end
    if value>=1024 then return fmt("%.1f KB",value/1024) end
    return fmt("%d B",value)
end
local function formatRate(hz)
    hz=tonumber(hz)
    if not hz or hz<=0 then return "—" end
    if hz>=1000 then
        if hz%1000==0 then return fmt("%d kHz",hz/1000) end
        return fmt("%.1f kHz",hz/1000)
    end
    return fmt("%d Hz",hz)
end
local function pick(value,fallback)
    if value==nil or value=="" then return fallback end
    return value
end
local function statsRows()
    local video=native("video-params",{})
    local audio=native("audio-params",{})
    local out=native("audio-out-params",{})
    local cache=native("demuxer-cache-state",{})
    local vtrack=native("current-tracks/video",{})
    local atrack=native("current-tracks/audio",{})
    local tracks=native("track-list",{})
    local duration=num("duration",0)
    local pos=num("time-pos",0)
    local size=tonumber((get("file-size","")))
    local counts={video=0,audio=0,sub=0}
    for _,track in ipairs(tracks) do
        if track.type=="video" and not track.albumart and not track.image then
            counts.video=counts.video+1
        elseif track.type=="audio" then
            counts.audio=counts.audio+1
        elseif track.type=="sub" then
            counts.sub=counts.sub+1
        end
    end
    local vbit=tonumber(vtrack["demux-bitrate"]) or tonumber((get("video-bitrate",""))) or 0
    local abit=tonumber(atrack["demux-bitrate"]) or tonumber((get("audio-bitrate",""))) or 0
    local avg=size and duration>0 and size*8/duration or 0
    local res=fmt("%d × %d",video.w or 0,video.h or 0)
    if video.dw and (video.dw~=video.w or video.dh~=video.h) then
        res=res..fmt("  →  %d × %d",video.dw,video.dh)
    end
    res=res..fmt("  @ %.2f fps",num("container-fps",0))
    local vcodec=pick(get("video-codec",""),pick(get("video-format",""),"—"))
    local vprofile=vtrack["codec-profile"]
    if vprofile and vprofile~="" then vcodec=vcodec.."  ·  "..vprofile end
    local acodec=pick(get("audio-codec",""),pick(get("audio-codec-name",""),"—"))
    local aprofile=atrack["codec-profile"]
    if aprofile and aprofile~="" then acodec=acodec.."  ·  "..aprofile end
    local pixel=pick(video.pixelformat,"—").."  ·  "..pick(video["aspect-name"],"—")
    local rotate=tonumber(video.rotate) or 0
    if rotate~=0 then pixel=pixel..fmt("  ·  rotated %d°",round(rotate)) end
    local chapters=#(native("chapter-list",{}) or {})
    local chapterText=fmt("%d / %d   ·   %d chapters",num("playlist-pos",0)+1,
        max(1,num("playlist-count",1)),chapters)
    return {
        {"Title",get("media-title","—")},
        {"Source",get("path","—")},
        {"Position / Duration",fmt("%s / %s  (%d%%)",timecode(pos),timecode(duration),
            duration>0 and round(pos/duration*100) or 0)},
        {"Viewport / Frames",fmt("%d × %d   /   %d dropped of %d",round(W*scale),round(H*scale),
            num("frame-drop-count",0),num("estimated-frame-number",0))},
        {"Resolution / FPS",res},
        {"Video codec",vcodec},
        {"Pixel format / Aspect",pixel},
        {"Color",fmt("%s  /  %s  /  %s  /  %s",video.primaries or "—",video.gamma or "—",
            video.colormatrix or "—",video.colorlevels or "—")},
        {"Audio codec",acodec},
        {"Audio stream",fmt("%s  ·  %s  ·  %s",formatBitrate(abit),
            formatRate(audio.samplerate or atrack["demux-samplerate"]),
            audio.channels or atrack["demux-channels"] or "—")},
        {"Bitrate",fmt("%s avg  ·  V %s  ·  A %s",formatBitrate(avg),formatBitrate(vbit),formatBitrate(abit))},
        {"Container / Size",fmt("%s  ·  %s",get("file-format","—"),formatBytes(size))},
        {"Tracks",fmt("%d video  ·  %d audio  ·  %d subtitle",counts.video,counts.audio,counts.sub)},
        {"Playlist / Chapters",chapterText},
        {"Volume / Speed",fmt("%d%%  /  %g×",round(num("volume",0)),num("speed",1))},
        {"A/V / Sub delay",fmt("%d ms  /  %d ms",round(num("audio-delay",0)*1000),round(num("sub-delay",0)*1000))},
        {"Display / Sync",fmt("%.2f Hz  ·  %s",num("display-fps",0),pick(get("video-sync",""),"—"))},
        {"Output (HW / VO / AO)",fmt("%s  /  %s  /  %s  ·  %s",pick(get("hwdec-current",""),"no"),
            pick(get("current-vo",""),"—"),pick(get("current-ao",""),"—"),
            fmt("%s  ·  %s",formatRate(out.samplerate),out.channels or "—"))},
        {"Read speed",fmt("%.0f kbps",num("cache-speed",0)*.008),chart=1},
        {"Cache size",fmt("%.2f MB",(cache["fw-bytes"] or 0)/1048576),chart=2},
        {"Buffer health",fmt("%.2f s",num("demuxer-cache-duration",0)),chart=3},
        {"Player",get("mpv-version","mpv")},
        {"Date",os.date("%Y-%m-%d   %H:%M:%S")},
    }
end
local function copy(value)
    local ok=mp.set_property("clipboard/text",value)
    flash(ok and "Copied to clipboard" or "Clipboard unavailable")
end
local function copyTranscript()
    local lines=native("sub-lines",{})
    if type(lines)~="table" then lines={} end
    local out={}
    for _,line in ipairs(lines) do
        local text=clean(type(line)=="table" and line.text or line)
        if text~="" then out[#out+1]=text end
    end
    if #out==0 then return flash("No transcript available") end
    copy(table.concat(out,"\n"))
end
local function share(when)
    local path=get("path","")
    if not path:find("://",1,true) then path=mp.command_native({"normalize-path",path}) end
    if when then
        if path:match("^https?://") then
            path=path:gsub("#.*$","")
            path=path..(path:find("?",1,true) and "&" or "?").."t="..floor(when).."s"
        else path=path.."  "..timecode(when) end
    end
    copy(path)
end
local captionLead,captionStartupLead=5,8
local prepareCaptionSeek
local function cancelSkip()
    if s.pendingSkip then s.pendingSkip:kill() s.pendingSkip=nil end
    s.skip=nil
end
local function exactSeek(t,mode)
    -- A user can skip immediately, before the first in-band caption arrives.
    if s.loaded and s.time<captionLead and not s.ccOptions then prepareCaptionSeek() end
    cmd("seek",t,mode)
end
local function seek(t)
    cancelSkip()
    if s.duration>0 then exactSeek(clamp(t,0,s.duration),"absolute+exact") end
end
local function skip(delta)
    if not s.loaded or not native("seekable") then return flash("Seeking unavailable") end
    local t=clock()
    local prev=s.skip
    local n=prev and prev.amount*delta>0 and t-prev.at<.65 and prev.amount or 0
    -- Send the first skip immediately. During a burst, avoid restarting a
    -- costly caption rebuild for each key repeat. Bound the wait for holds.
    local combine=prev and (s.pendingSkip or
        (s.ccOptions and t-prev.at<.18 and s.duration>0 and native("seeking")))
    -- A same-direction tap uses the pending target so time-pos cannot lag
    -- behind the accumulated amount (for example 5 -> 10 seconds).
    local base=(combine or n~=0) and prev.target or num("time-pos",s.time)
    local target=clamp(base+delta,0,s.duration)
    local since=combine and prev.since or t
    local born=n~=0 and prev and prev.born or t
    cancelSkip()
    s.skip={amount=n+delta,at=t,target=target,since=since,born=born}
    if combine and t-since<.45 then
        s.pendingSkip=mp.add_timeout(.065,function()
            s.pendingSkip=nil
            exactSeek(target,"absolute+exact")
        end)
    else
        s.skip.since=t
        if combine or n~=0 then exactSeek(target,"absolute+exact")
        else exactSeek(delta,"relative+exact") end
    end
end
local function volumeLimit()
    return min(s.previousMax and 200 or 100,num("volume-max",100))
end
local function boost()
    if s.previousMax then
        local cap=s.previousMax
        if num("volume",0)>min(100,cap) then set("volume",min(100,cap)) end
        set("volume-max",cap)
        s.previousMax=nil
        flash("Volume boost off")
    else
        local cap=num("volume-max",100)
        if not set("volume-max",200) then return flash("Volume boost unavailable") end
        s.previousMax=cap
        flash("Volume unlocked up to 200%")
    end
    s.menuRows=nil
end
local function volume(v)
    v=round(clamp(v,0,volumeLimit()))
    set("volume",v)
    set("mute",false)
    flash(v.."%",v==0 and "muted" or "volume")
end
local function adjustVolume(dir) volume(num("volume",0)+dir*opts.volumeStep) end
local function togglePlay()
    if native("eof-reached") then seek(0) set("pause",false)
    else set("pause",not native("pause")) end
    flash("",native("pause") and "pause" or "play")
end
local function word(title, name)
    return title:find("%f[%a]"..name.."%f[%A]") ~= nil
end

-- Only replace an automatically chosen partial track. Leave explicit choices,
-- disabled subtitles, other languages and the user's secondary track alone.
local function dialogueTrack(tracks, selected)
    if not opts.preferEnglishDialogue then return selected end
    local replace, best, score = false, nil, 0
    local secondary=num("secondary-sid")
    for _,track in ipairs(tracks) do
        if track.type=="sub" and track.id~=secondary then
            local name=(track.title or ""):lower()
            local lang=(track.lang or ""):lower():match("^%a+")
            local english=lang=="eng" or lang=="en" or word(name,"english")
            local full=word(name,"full") or word(name,"dialogue") or word(name,"dialog")
            local partial=not full and (track.forced or word(name,"forced") or word(name,"signs")
                or word(name,"songs") or word(name,"lyrics"))
            if track.id==selected then
                replace=partial and (english or not lang or lang=="und" or lang=="zxx")
            elseif english and not partial and not track.commentary and not word(name,"commentary") then
                local rank=full and 3 or word(name,"english") and 2 or 1
                if rank>score then best,score=track.id,rank end
            end
        end
    end
    return replace and best or selected
end

-- EIA-608 transmits a caption over many video frames. Preserve those frames
-- during exact seeks and discard events from the previous playback position.
local function applyCaptionOption(key,value)
    local current=native(key)
    local saved=s.ccOptions[key]
    if current==nil or current==value or (saved and current~=saved.applied) then return end
    if set("file-local-options/"..key,value) then
        saved=saved or {old=current}
        saved.applied=value
        s.ccOptions[key]=saved
    end
end
local function captionProtection(enabled)
    if enabled then
        s.ccOptions=s.ccOptions or {}
        applyCaptionOption("sub-clear-on-seek",true)
        applyCaptionOption("hr-seek-framedrop",false)
        -- Discovering the track costs some of the initial lead-in. Once the
        -- decoder is ready, shorten subsequent seeks to the normal minimum.
        local key="hr-seek-demuxer-offset"
        local saved=s.ccOptions[key]
        local baseline=saved and saved.old or num(key,0)
        applyCaptionOption(key,max(baseline,s.ccPending or captionLead))
    elseif s.ccOptions then
        for key,value in pairs(s.ccOptions) do
            if native(key)==value.applied then set("file-local-options/"..key,value.old) end
        end
        s.ccOptions=nil
    end
end

-- Check a bounded sample of a local MP4 before mpv creates its tracks.
-- A positive ATSC identifier lets mpv select the CC decoder from frame one.
-- Never infer the absence of captions from a missing marker.
local function hasCaptionPackets(file)
    for i=1,12 do
        local header=file:read(8)
        if not header or #header<8 then return false end
        local box=header:sub(5)
        if i==1 and box~="ftyp" then return false end
        local a,b,c,d=header:byte(1,4)
        local size=((a*256+b)*256+c)*256+d
        if size<8 then return false end
        if box=="mdat" then
            local data=file:read(min(size-8,65536))
            return data and data:find("\181\000\049GA94\003",1,true)
        end
        if not file:seek("cur",size-8) then return false end
    end
end
local function resuming()
    local start=get("start","none")
    return start~="none" and tonumber(start)~=0
end
mp.add_hook("on_load",50,function()
    if not opts.repairClosedCaptions or not resuming()
        or native("sub-create-cc-track")~=false or native("option-info/sub-create-cc-track/set-from-commandline")
        or native("option-info/sub-create-cc-track/set-locally")
        or get("file-local-options/sid")=="no" or get("file-local-options/vid")=="no" then return end
    local path=get("path","")
    if not path:lower():match("%.mp4$") or path:find("://",1,true) or path:match("^[/\\][/\\]") then return end
    local info=utils.file_info(path)
    if not info or not info.is_file then return end
    local file=io.open(path,"rb")
    if not file then return end
    local found=hasCaptionPackets(file)
    file:close()
    if found then set("file-local-options/sub-create-cc-track",true) end
end)

-- mpv can discover EIA-608 inside decoded video frames, after the initial
-- seek has already started. Protect that seek before selecting the tracks.
-- Only speculate for seekable local video without a separate subtitle track.
prepareCaptionSeek=function()
    if not opts.repairClosedCaptions or not native("seekable") or native("demuxer-via-network")
        or get("file-local-options/sid")=="no" or get("file-local-options/vid")=="no" then return end
    local video,cc,other=false,false,false
    for _,t in ipairs(native("track-list",{})) do
        if t.type=="video" and not t.image and not t.albumart then video=true end
        if t.type=="sub" then
            if t.codec=="eia_608" then cc=true else other=true end
        end
    end
    if video and (cc or not other) then
        s.ccPending=cc and captionLead or captionStartupLead
        captionProtection(true)
    end
end
local function captionCodecChanged()
    if not s.loaded or not opts.repairClosedCaptions then return end
    local codec=get("current-tracks/sub/codec")
    if s.ccPending and not codec then return end
    captionProtection(codec=="eia_608")
end
mp.add_hook("on_preloaded",50,function()
    if resuming() then prepareCaptionSeek() end
end)
mp.register_event("playback-restart",function()
    if not s.ccPending then return end
    s.ccPending=nil
    captionCodecChanged()
end)

local function selectSubtitle(id)
    local changed=num("sid")~=id
    if not set("sid",id) then return end
    -- Selecting a new in-band decoder mid-line misses the earlier packets.
    -- Rebuild at the current frame only when switching into local EIA-608.
    if changed and opts.repairClosedCaptions and get("current-tracks/sub/codec")=="eia_608"
        and native("seekable") and not native("demuxer-via-network")
        and not native("eof-reached") and num("time-pos",0)>0 then
        captionProtection(true)
        cmd("seek",0,"relative+exact")
    end
end
local function captions()
    local first
    for _,t in ipairs(s.tracks) do if t.type=="sub" then first=t.id break end end
    if not first then return flash("No subtitles available") end
    local active=native("sub-visibility") and num("sid")
    if not num("sid") then selectSubtitle(dialogueTrack(s.tracks,first)) end
    set("sub-visibility",not active)
    s.menuRows=nil
    flash(active and "Captions off" or "Captions on","cc")
end
-- Playback speed is shared by the key bindings, toast, menu and slider.
local SPEED={min=.25,max=3,step=.25,fine=.05}
local function speed(v,announce)
    local target=clamp(round(v*20)/20,SPEED.min,SPEED.max)
    if num("speed")~=target then set("speed",target) end
    if announce or s.menu~="speed" then
        flash(fmt("Playback speed  ·  %g×",num("speed",1)),"speed")
    end
end
local function changeSpeed(delta,announce) speed(num("speed",1)+delta,announce) end
-- KDE Wayland PiP is owned by kwin-pip.lua; the controller only toggles it.
local function miniplayerActive()
    return native("user-data/pip/on")==true
end
local function toggleMiniplayer()
    cmd("script-message-to","kwin_pip","toggle")
end
local function toggleLoop()
    local on=get("loop-file","no")=="no"
    mp.set_property("loop-file",on and "inf" or "no")
    s.menuRows=nil
    flash(on and "Loop on" or "Loop off","loop")
end
local function autoplay()
    local on=get("keep-open")=="always"
    mp.set_property("keep-open",on and "yes" or "always")
    flash(on and "Autoplay on" or "Autoplay off")
end
local function jumpChapter(dir)
    if #s.chapters==0 then return flash("No chapters available") end
    local i=chapterAt(num("time-pos",s.time))
    local c=s.chapters[i+dir]
    if c then seek(c.time) flash(title(c,i+dir))
    elseif dir<0 then seek(0)
    else flash("Last chapter") end
end
-- A bitmap cover would obscure an ASS menu or the shortcut list.
local function closeGrid()
    if s.panel=="playlist" then s.panel=nil end
    s.grid=0
end
local function menu(which,x,y)
    local previous=s.menu
    if which then closeGrid() end
    s.rows,s.menuRows,s.menuRowsAt=nil,nil,0
    s.menu=which
    s.menuX,s.menuY=x,y
    s.page,s.focus=0,nil
    if which and previous and previous~=which then
        -- Submenu pages slide in from the side instead of snapping.
        s.menuDir=which=="settings" and -1 or 1
        s.menuAt=clock()
    else
        s.menuDir,s.menuAt=0,0
        s.opened=clock()
    end
    wake()
end
local function panel(which)
    menu(nil)
    s.panel=which
    if which then s.offset=0 end
    if which=="chapters" then s.offset=max(0,chapterAt(s.time)-2)
    elseif which=="playlist" then
        s.stats=false
        s.gridFocus=num("playlist-pos",0)+1
        s.gridCols=nil
        s.gridKeyboard=false
    elseif which=="transcript" then s.linesAt=0 end
    s.panelScroll,s.panelVelocity=s.offset or 0,0
end
local function showStats(mode)
    closeGrid()
    menu(nil)
    s.stats=s.stats~=mode and mode or false
    s.keyScroll=0
    s.readKeys=0
end
local function dismiss()
    if s.menu then menu(nil)
    elseif s.stats then s.stats=false
    elseif s.panel then panel(nil)
    elseif miniplayerActive() then toggleMiniplayer()
    elseif native("fullscreen") then set("fullscreen",false)
    else s.last=0 end
end
local function screenshot()
    cmd("screenshot","subtitles")
end
local function togglePanel(name) if s.panel==name then panel(nil) else panel(name) end end
local function toggleMenu(name) if s.menu==name then menu(nil) else menu(name) end end
local function gridMove(dx,dy)
    wake()
    local cols=s.gridCols or 1
    s.gridFocus=clamp(s.gridFocus+dx+dy*cols,1,#s.playlist)
    s.gridKeyboard=true
    local row=floor((s.gridFocus-1)/cols)
    s.offset=clamp(s.offset,row-(s.gridRows or 1)+1,row)
end
local function playCard(index)
    panel(nil)
    if index~=num("playlist-pos",0)+1 then cmd("playlist-play-index",index-1) end
end
local function nav(dir)
    if s.menu=="speed" then changeSpeed(-dir*SPEED.fine)
    elseif s.menu and s.rows then
        local count=#s.rows
        s.focus=((s.focus or (dir>0 and 0 or 1))+dir-1)%max(1,count)+1
        s.page=clamp(s.page,s.focus-s.visibleRows,s.focus-1)
    elseif s.stats=="keys" then s.keyScroll=max(0,s.keyScroll+dir)
    elseif s.panel=="playlist" then gridMove(0,dir)
    elseif s.panel then s.offset=max(0,s.offset+dir)
    else adjustVolume(-dir) end
end
local function activate()
    if s.menu=="speed" then menu(nil)
    elseif s.menu and s.rows then
        local row=s.rows[s.focus or (s.page+1)]
        if row then row.fn() end
    elseif s.panel=="playlist" then playCard(s.gridFocus)
    else set("fullscreen",not native("fullscreen")) end
end

local function space(e)
    if e.event=="press" then togglePlay()
    elseif e.event=="down" then
        s.hold=mp.add_timeout(.45,function()
            if not native("pause") and not s.drag then
                s.fast=num("speed",1)
                set("speed",2)
            end
        end)
    elseif e.event=="up" and s.hold then
        s.hold:kill()
        s.hold=nil
        if s.fast then set("speed",s.fast) s.fast=nil
        elseif not e.canceled then togglePlay() end
    end
end
-- The same action IDs drive buttons, the shortcut reference and hover hints.
local function action(id,description,keys,fn,repeated)
    s.actions[id]={name=description,fn=fn}
    if opts.shortcuts then
        for i,key in ipairs(keys) do
            local name=id.."-"..i
            s.keys["script-binding "..mp.get_script_name().."/"..name]=id
            if key=="SPACE" then mp.add_forced_key_binding(key,name,space,{complex=true})
            else mp.add_forced_key_binding(key,name,fn,{repeatable=repeated or false}) end
        end
    end
end
action("play","Play / pause",{"k","SPACE"},togglePlay)
action("mute","Mute / unmute",{"m"},function()
    set("mute",not native("mute"))
    flash("",native("mute") and "muted" or "volume")
end)
action("up","Volume up / navigate up",{"UP"},function() nav(-1) end,true)
action("down","Volume down / navigate down",{"DOWN"},function() nav(1) end,true)
action("sync","Reset audio delay",{"Ctrl+0"},function()
    if set("audio-delay",0) then mp.osd_message("A/V delay  0 ms") end
end)
action("full","Toggle fullscreen",{"f"},function() set("fullscreen",not native("fullscreen")) end)
action("pip","Miniplayer",{"i"},toggleMiniplayer)
action("theater","Toggle theater mode",{"t"},function()
    set("fullscreen",false)
    set("window-maximized",not native("window-maximized"))
end)
action("cc","Toggle captions",{"c"},captions)
action("loop","Loop video",{"r"},toggleLoop)
action("auto","Toggle autoplay",{"a"},autoplay)
action("settings","Playback settings",{"g"},function() toggleMenu("settings") end)
action("speed","Playback speed",{},function() toggleMenu("speed") end)
action("context","More options",{"MENU"},function() toggleMenu("context") end)
action("chapters","In this video",{"h"},function() togglePanel("chapters") end)
action("transcript","Transcript",{"V"},function() togglePanel("transcript") end)
action("playlist","More videos",{"v","p"},function() togglePanel("playlist") end)
action("stats","Stats for nerds",{"I"},function() showStats("stats") end)
action("keys","Keyboard shortcuts",{"?"},function() showStats("keys") end)
action("share","Copy URL or path",{"Ctrl+c"},function() share() end)
action("copytime","Copy at current time",{"Ctrl+Shift+c"},function() share(s.time) end)
action("shot","Save screenshot",{"s"},screenshot)
action("quit","Quit player",{"q"},function() cmd("quit") end)
action("escape","Close / exit fullscreen",{"ESC"},dismiss)
action("enter","Select / toggle fullscreen",{"ENTER"},activate)
action("prev","Previous video",{"P"},function()
    if num("playlist-pos",0)>0 then cmd("playlist-prev","weak") else seek(0) end
end)
action("next","Next video",{"N"},function() cmd("playlist-next","weak") end)
action("prior","Previous chapter",{"Ctrl+LEFT"},function() jumpChapter(-1) end,true)
action("following","Next chapter",{"Ctrl+RIGHT"},function() jumpChapter(1) end,true)
action("slower","Decrease playback speed",{"<"},function() changeSpeed(-SPEED.step,true) end,true)
action("faster","Increase playback speed",{">"},function() changeSpeed(SPEED.step,true) end,true)
action("frame","Next frame",{"."},function() cmd("frame-step") end,true)
action("unframe","Previous frame",{","},function() cmd("frame-back-step") end,true)
action("start","Beginning",{"HOME"},function() seek(0) end)
action("end","End",{"END"},function() seek(s.duration) end)
for _,pair in ipairs({{"LEFT",-opts.skipBy},{"RIGHT",opts.skipBy},{"j",-opts.skipByMore},{"l",opts.skipByMore}}) do
    local delta=pair[2]
    local arrow=pair[1]=="LEFT" or pair[1]=="RIGHT"
    action("skip"..pair[1],fmt("Seek %+g seconds",delta),{pair[1]},function()
        if s.panel=="playlist" and arrow and not s.menu then gridMove(delta>0 and 1 or -1,0)
        else skip(delta) end
    end,true)
end
for i=0,9 do
    local fraction=i/10
    action("percent"..i,"Jump to "..i*10 .."%",{tostring(i)},function() seek(s.duration*fraction) end)
end
local function run(id) return s.actions[id].fn end
local function keyName(k)
    if k:match("%+%u$") then return (k:gsub("%+(%u)$","+Shift+%1")) end
    if #k==1 and k:match("%u") then return "Shift+"..k end
    return (k:gsub("^(%l)$",string.upper):gsub("%+(%l)$",function(c) return "+"..c:upper() end):gsub("^SPACE$","Space"):gsub("RIGHT$","→"):gsub("LEFT$","←"):gsub("^UP$","↑"):gsub("^DOWN$","↓"))
end
local aliases={["cycle pause"]="play",["cycle fullscreen"]="full",["cycle mute"]="mute",
    ["cycle sub-visibility"]="cc",["quit"]="quit",["screenshot"]="shot",["cycle window-maximized"]="theater",
    ["cycle window-minimized"]="minimize",["playlist-next"]="next",["playlist-prev"]="prev"}
local function readBindings()
    s.readKeys=now+2
    local active={}
    for _,b in ipairs(native("input-bindings",{})) do
        local old=active[b.key]
        if b.priority>=0 and (not old or (old.is_weak and not b.is_weak)
            or (old.is_weak==b.is_weak and old.priority<b.priority)) then active[b.key]=b end
    end
    s.help,s.hints={
        {key="Click",desc="Play / pause",group=1},
        {key="Double-click",desc="Toggle fullscreen",group=1},
        {key="Right-click",desc="More options",group=1},
        {key="Hold click / Space",desc="Play at 2×",group=1},
        {key="Drag upward",desc="Precise seeking on the timeline",group=1},
        {key="Mouse wheel",desc="Volume / seek on timeline",group=1},
    },{}
    local preferred={}
    for key,b in pairs(active) do
        local command=b.cmd:gsub("^nonscalable ","")
        local id=s.keys[command] or aliases[command]
        local ours=b.owner==mp.get_script_name()
        if id or (not ours and b.cmd~="ignore") then
            local name=keyName(key)
            if id and not key:find("MBTN") then
                -- Prefer the controller's keyboard binding over media keys
                -- such as NEXT, even when the latter has a shorter name.
                local rank=(s.keys[command] and 0 or 100)+#name
                if id=="playlist" and key=="v" then rank=0 end
                if rank<(preferred[id] or math.huge) then s.hints[id],preferred[id]=name,rank end
            end
            local desc=s.actions[id] and s.actions[id].name or b.comment or b.cmd
            s.help[#s.help+1]={key=name,desc=desc,group=id and 1 or 2}
        end
    end
    table.sort(s.help,function(a,b)
        if a.group~=b.group then return a.group<b.group end
        return a.desc==b.desc and a.key<b.key or a.desc<b.desc
    end)
    if s.hints.up and s.hints.down then s.hints.volume=s.hints.up.." "..s.hints.down end
    if s.hints.faster and s.hints.slower then s.hints.speed=s.hints.slower.." "..s.hints.faster end
end


local function switch(x,y,on,auto,key,dt)
    key=key or (auto and "auto" or "switch")
    local target=on and 1 or 0
    local state=s.toggles[key]
    if not state then
        state={v=target,target=target}
        s.toggles[key]=state
    else
        state.target=target
        if dt and state.v~=target then
            local step=1-math.exp(-dt/.055)
            state.v=state.v+(target-state.v)*step
            if abs(target-state.v)<.002 then state.v=target end
        elseif not dt then state.v=target end
    end
    local v=state.v
    local track=round(255*v)
    box(x-19,y-11,38,22,11,fmt("%02X%02X%02X",track,track,track),.5+v*.46)
    local pos=x+(-8+16*v)
    local knob=round(255*(1-v))
    dot(pos,y,9,fmt("%02X%02X%02X",knob,knob,knob))
    if auto then
        local mark=round(255*v)
        icon(on and "play" or "pause",pos,y,11,fmt("%02X%02X%02X",mark,mark,mark))
    end
end
local function switchesAnimating()
    for _,state in pairs(s.toggles or {}) do
        if abs((state.v or 0)-(state.target or 0))>.002 then return true end
    end
    return false
end
local function scrollBar(x,y,height,offset,visible,total,kind)
    if visible>=total then return end
    local h=max(22,height*visible/total)
    local pos=y+(height-h)*offset/(total-visible)
    box(x-2,y,4,height,2,white,.09)
    box(x-2,pos,4,h,2,white,.65)
    if region("scroll",x-6,y,12,height) then
        hot.scroll={kind=kind,y=y,h=h,top=pos,range=height-h,count=total-visible}
    end
end
-- Skip Silence is one script with audio-filter and subtitle-cue detectors.
-- The controller owns the mode selection so only one detector is active.
local skipSilence={
    last="audio",
    ids={off=true,audio=true,sub=true},
    labels={off="Off",audio="Audio",sub="Subtitles"},
    modes={
        {id="off",name="Off",best="Original playback, no skipping"},
        {id="audio",name="Audio",best="Best for noisy audio or missing subtitles"},
        {id="sub",name="Subtitles",best="Best for text captions with long gaps"},
    },
}
function skipSilence.enabled()
    return native("user-data/skipsilence/enabled")==true
end
function skipSilence.active()
    if s.skipSilencePending then return s.skipSilencePending end
    if not skipSilence.enabled() then return "off" end
    return native("user-data/skipsilence/mode")=="sub" and "sub" or "audio"
end
function skipSilence.name(id)
    return skipSilence.labels[id] or "Off"
end
function skipSilence.set(id)
    if not skipSilence.ids[id] then return end
    if s.skipSilenceCheck then s.skipSilenceCheck:kill() end
    local previousLast=skipSilence.last
    cmd("script-message-to","skipsilence","set-mode",id,"no-osd")
    s.skipSilencePending=id
    if id~="off" then skipSilence.last=id end
    s.menuRows=nil
    -- Respond immediately; reconcile asynchronously once the script publishes
    -- its state, so the UI never waits on a message round trip.
    flash(id=="off" and "Skip silence off" or "Skip silence: "..skipSilence.name(id))
    s.skipSilenceCheck=mp.add_timeout(.09,function()
        s.skipSilenceCheck=nil
        s.skipSilencePending=nil
        local active=skipSilence.active()
        if (id=="off" and active~="off") or (id~="off" and active~=id) then
            skipSilence.last=previousLast
            return flash("Skip silence unavailable")
        end
        if id=="sub" and native("user-data/skipsilence/subtitles_available")==false then
            flash("Skip silence: Subtitles need a text track")
        end
    end)
end
function skipSilence.toggle()
    local active=skipSilence.active()
    if active~="off" then
        skipSilence.set("off")
    else
        local scriptMode=native("user-data/skipsilence/mode")
        if scriptMode~="audio" and scriptMode~="sub" then scriptMode=skipSilence.last end
        skipSilence.set(scriptMode)
    end
end
-- Native mpv exposure blur; no shader or aspect-ratio override needed.
local ambient={}
function ambient.enabled()
    return get("border-background","")=="blur"
end
function ambient.toggle()
    local on=ambient.enabled()
    if not set("border-background",on and "color" or "blur") then
        return flash("Ambient border unavailable")
    end
    s.menuRows=nil
    flash(on and "Ambient border off" or "Ambient border on","ambient")
end

-- Audio normalization is one managed filter group with modes. Changing modes
-- replaces only known normalization filters, so skipsilence's detection filter
-- survives, and the selected mode is reapplied when the next file loads.
local audioNormLabel=layout.."-audionorm"
local audioNormModes={
    {name="Loudness",graph="loudnorm=I=-16:TP=-3:LRA=4",best="Consistent level across mixed sources"},
    {name="Dynamic",graph="dynaudnorm=f=75:g=25:p=0.55",best="Balanced everyday default"},
    {name="Stable volume",graph="dynaudnorm=f=150:g=9",best="Louder, steadier quiet dialogue"},
    {name="Vocal boost",graph="highpass=f=80,equalizer=f=250:t=q:w=1:g=-2,equalizer=f=2500:t=q:w=1.2:g=4,equalizer=f=4500:t=q:w=1.5:g=2,dynaudnorm=f=150:g=9:p=0.8",best="Clearer speech and dialogue"},
    {name="Off",best="Original dynamics, no processing"},
}
audioNormModes.selected=2
local function normalizationFilter(f)
    local graph=f.name=="lavfi" and type(f.params)=="table" and tostring(f.params.graph or "") or ""
    return graph:find("loudnorm",1,true)~=nil or graph:find("dynaudnorm",1,true)~=nil
        or f.name=="loudnorm" or f.name=="dynaudnorm"
end
local function audioNormalizationMode()
    local found=0
    for _,f in ipairs(native("af",{})) do
        if normalizationFilter(f) then
            local graph=f.name=="lavfi" and type(f.params)=="table" and tostring(f.params.graph or "") or ""
            if graph:find("loudnorm",1,true) or f.name=="loudnorm" then return 1 end
            if graph:find("dynaudnorm",1,true) or f.name=="dynaudnorm" then
                if graph:find("equalizer",1,true) or graph:find("highpass",1,true) then found=4
                elseif graph:find("f=150",1,true) and graph:find("g=9",1,true) then found=3
                elseif found==0 then found=2 end
            end
        end
    end
    return found~=0 and found or #audioNormModes
end
local function applyAudioNormalization(index)
    local mode=audioNormModes[index]
    local kept,changed={},false
    for _,f in ipairs(native("af",{})) do
        if normalizationFilter(f) then changed=true else kept[#kept+1]=f end
    end
    if mode.graph then
        kept[#kept+1]={name="lavfi",label=audioNormLabel,enabled=true,params={graph=mode.graph}}
        changed=true
    end
    if changed and not mp.set_property_native("af",kept) then return false end
    return audioNormalizationMode()==index
end
local function setAudioNormalization(index)
    if not applyAudioNormalization(index) then return flash("Audio normalization unavailable") end
    audioNormModes.selected=index
    s.menuRows=nil
    local mode=audioNormModes[index]
    flash(mode.name=="Off" and "Audio normalization off" or "Audio normalization: "..mode.name)
end
local function cycleAudioNormalization()
    setAudioNormalization(audioNormalizationMode()%#audioNormModes+1)
end
local function audioNormalizationName()
    return audioNormModes[audioNormalizationMode()].name
end
local function trackName(t)
    return t.title or t.lang or (t["demux-h"] and t["demux-h"].."p") or t.codec or "Track "..t.id
end

-- Only offer video streams the player can actually select. A file may
-- contain several camera angles at the same resolution, or just cover art.
-- Remote tracks above the 1080p streaming cap stay hidden.
local function videoQualities()
    local list,current,blocked={},nil,nil
    local path=get("path","")
    local remote=path:match("^https?://") or path:match("^ytdl://")
    for _,t in ipairs(s.tracks) do
        if t.type=="video" and not t.albumart and not t.image then
            local h=tonumber(t["demux-h"]) or (t.selected and num("height")) or 0
            local fps=round(tonumber(t["demux-fps"]) or (t.selected and num("container-fps")) or 0)
            local name=h>0 and h.."p"..(fps>=50 and fps or "") or trackName(t)
            local badge=h>=4320 and "8K" or h>=2160 and "4K" or h>=720 and "HD" or nil
            if remote and h>1080 then
                if t.selected then blocked={name=name,h=h,badge=badge} end
            else
                local q={id=t.id,name=name,h=h,fps=fps,badge=badge,title=t.title}
                list[#list+1]=q
                if t.selected then current=q end
            end
        end
    end
    table.sort(list,function(a,b)
        if a.h~=b.h then return a.h>b.h end
        if a.fps~=b.fps then return a.fps>b.fps end
        return a.id<b.id
    end)
    return list,current,#list>1 and get("file-local-options/vid")=="auto",blocked
end

local function menuRows()
    local rows={}
    local function add(name,ico,fn,id,value,sub)
        rows[#rows+1]={name=name,ico=ico,fn=fn,id=id,value=value,sub=sub}
    end
    local function go(name,ico,page,value,id)
        add(name,ico,function() menu(page) end,id,value or "",true)
    end
    local function once(name,ico,id,fn)
        add(name,ico,function() local f=fn or run(id) menu(nil) f() end,id)
    end
    local function choice(name,selected,fn)
        add(name,selected and "check",function() fn() menu("settings") end)
    end
    local m=s.menu
    if m=="context" then
        add("Loop","loop",run("loop"),"loop",get("loop-file")~="no")
        local web=get("path",""):match("^https?://")
        if web then
            once("Copy video URL","share","share")
            once("Copy URL at current time","share","copytime")
        end
        once("Copy transcript","text","copytranscript",copyTranscript)
        once("Copy debug info","list",nil,function()
            local out={}
            for _,row in ipairs(statsRows()) do out[#out+1]=row[1]..": "..row[2] end
            copy(table.concat(out,"\n"))
        end)
        once("Keyboard shortcuts","text","keys")
        once("Stats for nerds","info","stats")
    elseif m=="settings" then
        local current={sub="Off",audio="Off"}
        for _,t in ipairs(s.tracks) do
            if t.selected and (t.type~="sub" or native("sub-visibility")) then
                current[t.type]=trackName(t)
            end
        end
        go("Skip silence","speed","skipsilence",skipSilence.name(skipSilence.active()))
        go("Audio normalization","wave","audionorm",audioNormalizationName())
        add("Volume boost","volume",boost,nil,s.previousMax~=nil)
        add("Ambient border","ambient",ambient.toggle,"ambient",ambient.enabled())
        go("Audio track","speaker","audio",current.audio)
        go("Subtitles/CC","cc","sub",current.sub,"cc")
        local list,video,auto,blocked=videoQualities()
        go("Quality","quality","video",video and video.name or blocked and "Above 1080p cap" or (#list>0 and "Off" or "Unavailable"))
        rows[#rows].badge=video and video.badge or (blocked and blocked.badge)
        rows[#rows].auto=auto and video~=nil
    elseif m=="video" then
        local list,current,auto,blocked=videoQualities()
        for i,q in ipairs(list) do
            choice(q.name,not auto and q==current,function()
                if #list>1 or q~=current then set("file-local-options/vid",q.id) end
            end)
            local r=rows[#rows]
            r.badge=q.badge
            if #list==1 then
                r.detail="Only quality available"
            elseif (list[i-1] and list[i-1].name==q.name) or (list[i+1] and list[i+1].name==q.name) then
                r.detail=(q.title and q.title.."  ·  " or "").."Track "..q.id
            end
        end
        if #list>1 then
            choice("Auto",auto,function() mp.set_property("file-local-options/vid","auto") end)
        elseif #list==0 then
            add(blocked and "Current track is above 1080p" or "No video tracks",nil,function() menu("settings") end)
        end
        local ytdl=native("user-data/mpv/ytdl/json-subprocess-result")
        if type(ytdl)=="table" and ytdl.status==0 then
            once("All streaming formats…","quality",nil,function()
                cmd("script-binding","quality_menu/video_formats_toggle")
            end)
            rows[#rows].detail="Full yt-dlp format list"
        end
    elseif m=="skipsilence" then
        local active=skipSilence.active()
        for _,mode in ipairs(skipSilence.modes) do
            choice(mode.name,active==mode.id,function() skipSilence.set(mode.id) end)
            rows[#rows].detail=mode.best
        end
    elseif m=="audionorm" then
        local active=audioNormalizationMode()
        for i,mode in ipairs(audioNormModes) do
            choice(mode.name,i==active,function() setAudioNormalization(i) end)
            rows[#rows].detail=mode.best
        end
    else
        local sub=m=="sub"
        if sub then choice("Off",not native("sub-visibility") or not num("sid"),function() set("sub-visibility",false) end) end
        local n=#rows
        for _,t in ipairs(s.tracks) do
            if t.type==m then
                choice(trackName(t).."   ·   "..t.id,t.selected and (not sub or native("sub-visibility")),function()
                    if sub then
                        selectSubtitle(t.id)
                        set("sub-visibility",true)
                    else set("aid",t.id) end
                end)
            end
        end
        if #rows==n then add("No tracks available",nil,function() menu("settings") end) end
    end
    return rows
end
-- Give slow motion a little more travel. Both mappings meet at 1x.
local normal=3/7
local function speedFraction(v)
    return v<=1 and (v-.25)/.75*normal or normal+(v-1)/2*(1-normal)
end
local function sliderSpeed(f)
    return f<=normal and .25+.75*f/normal or 1+2*(f-normal)/(1-normal)
end
local function menuTransition()
    if not s.menuAt or s.menuAt==0 then return 0,1 end
    local t=clamp((now-s.menuAt)/.17,0,1)
    local reverse=1-(1-t)^3
    return (s.menuDir or 0)*24*(1-reverse),reverse
end
local function drawSpeedMenu()
    local w,h=min(330,W-24),min(250,H-76)
    local x=W-w-12
    local slide,pageAlpha=menuTransition()
    local open=clamp((now-s.opened)*8,0,1)
    opacity=open*pageAlpha
    local y=H-62-h+8*(1-open)
    x=x+slide
    local unit=h/250
    local v=num("speed",1)
    region("menu",x,y,w,h)
    box(x,y,w,h,12,black,.65)
    if region("back",x,y,w,56*unit,function() menu(nil) end,"Close") then
        box(x+3,y+3,w-6,56*unit-6,10,white,.1)
    end
    icon("back",x+24,y+28*unit,15)
    label(x+48,y+28*unit,"Playback speed",13,4,true)
    box(x,y+56*unit,w,1,0,white,.18)
    label(x+w/2,y+92*unit,fmt("%.2fx",v),min(18,26*unit),5,true)
    local cy=y+142*unit
    for _,direction in ipairs({-1,1}) do
        local cx=x+(direction<0 and 32 or w-32)
        local r=min(16,22*unit)
        local over=region("rowStep"..direction,cx-20,cy-r,40,2*r,function() changeSpeed(direction*SPEED.fine) end)
        dot(cx,cy,r,white,over and .27 or .12)
        box(cx-5,cy-1.2,10,2.4,1,white)
        if direction>0 then box(cx-1.2,cy-5,2.4,10,1,white) end
    end
    local start,width=x+64,w-128
    local amount=width*clamp(speedFraction(v),0,1)
    local over=region("rowSpeed",start-10,cy-16,width+20,32)
    box(start,cy-2,width,4,2,white,.42)
    box(start,cy-2,amount,4,2,white)
    dot(start+amount,cy,(over or s.drag and s.drag.id=="rowSpeed") and 9 or 8,white)
    local pw=(w-64)/5
    for i,preset in ipairs({1,1.25,1.5,2,3}) do
        local left=x+16+(i-1)*(pw+8)
        local top=y+183*unit
        local hover=region("rowPreset"..i,left,top,pw,32*unit,function() speed(preset) end)
        box(left,top,pw,32*unit,16,white,hover and .3 or v==preset and .21 or .11)
        label(left+pw/2,top+16*unit,fmt(preset==1.25 and "%.2f" or "%.1f",preset),12,5,true)
        if i==1 then label(left+pw/2,y+226*unit,"Normal",10,5,true,white,.74) end
    end
    opacity=1
end
local headings={audio="Audio track",sub="Subtitles/CC",audionorm="Audio normalization",skipsilence="Skip silence",video="Quality"}
local function qualityLabel(x,y,value,badge,auto,right,limit)
    local main,width=fit((auto and "Auto (" or "")..value,14,limit)
    local endWidth=auto and 6 or 0
    if right then
        x=x-(badge and 18 or 0)-endWidth
        label(x,y,main,14,6)
    else
        label(x,y,main,14,4)
        x=x+width
    end
    if badge then
        label(x+2,y-5,badge,10,4,true,white,.8)
        x=x+18
    end
    if auto then label(x,y,")",14,4) end
end
local function drawMenu(dt)
    if s.menu=="speed" then return drawSpeedMenu() end
    local context=s.menu=="context"
    local heading=headings[s.menu]
    local rows=s.menuRows
    if not rows or now>=s.menuRowsAt then
        rows=menuRows()
        s.menuRows,s.menuRowsAt=rows,now+.15
    end
    local rh=context and 40 or 48
    local top=heading and 53 or 8
    local count=clamp(floor((H-top-85)/rh),1,#rows)
    local w=min(W-24,context and 324 or s.menu=="video" and 262 or s.menu=="settings" and 342 or (s.menu=="audionorm" or s.menu=="skipsilence") and 360 or 306)
    local h=count*rh+top+8
    local x=clamp(s.menuX or W-12-w,12,W-w-12)
    local y=clamp(s.menuY or H-62-h,8,H-h-62)
    s.rows,s.visibleRows=rows,count
    s.page=clamp(s.page,0,#rows-count)
    local slide,pageAlpha=menuTransition()
    local open=clamp((now-s.opened)*8,0,1)
    opacity=open*pageAlpha
    x=x+slide
    y=y+8*(1-open)
    region("menu",x,y,w,h)
    box(x,y,w,h,13,black,.65)
    if heading then
        if region("back",x,y,w,48,function() menu("settings") end,"Back") then box(x+3,y+3,w-6,42,10,white,.12) end
        icon("back",x+23,y+24,15)
        label(x+44,y+24,heading,15,4,true)
        box(x,y+48,w,1,0,white,.19)
    end
    for i=1,count do
        local j=i+s.page
        local r=rows[j]
        local cy=y+top+rh*(i-.5)
        local hovered=region("row"..j,x+3,cy-rh/2,w-6,rh,r.fn,r.name,r.id)
        if hovered or s.focus==j then box(x+5,cy-rh/2+1,w-10,rh-2,8,white,.13) end
        icon(r.ico,x+28,cy,r.ico=="check" and 16 or 23)
        local hint=r.id and s.hints[r.id]
        local value=type(r.value)=="string" and r.value or ""
        local text=fit(r.name,14,r.sub and w-148 or w-55-(r.value~=nil and 65 or hint and 65 or 0))
        if s.menu=="video" then
            qualityLabel(x+44,cy-(r.detail and 8 or 0),r.name,r.badge,false,false,w-84)
            if r.detail then label(x+44,cy+9,fit(r.detail,12,w-68),12,4,false,white,.76) end
        elseif r.detail then
            local tx=x+(s.menu=="settings" and 64 or 48)
            label(tx,cy-8,fit(r.name,14,w-64),14,4)
            label(tx,cy+10,fit(r.detail,11.5,w-64),11.5,4,false,white,.72)
        else
            label(x+(s.menu=="settings" and 64 or 48),cy,text,14,4)
        end
        if r.sub then
            if r.ico=="quality" then
                qualityLabel(x+w-36,cy,value,r.badge,r.auto,true,w-164)
            else
                label(x+w-35,cy,fit(value,14,w-204),14,6,false,white,.78)
            end
            icon("right",x+w-22,cy,11,white,.78)
        elseif type(r.value)=="boolean" then switch(x+w-38,cy,r.value,false,s.menu..":"..(r.id or r.name),dt)
        elseif hint then label(x+w-18,cy,hint,12,6,false,white,.72)
        elseif type(r.value)=="string" and value~="" then
            label(x+w-20,cy,fit(value,14,w-204),14,6,false,white,.78)
        end
    end
    scrollBar(x+w-6,y+top,count*rh,s.page,count,#rows,"page")
    opacity=1
end

local function sampleStats()
    if now<(s.nextSample or 0) then return end
    s.nextSample=now+.5
    s.statRows=statsRows()
    local values={num("cache-speed",0),num("demuxer-cache-state/fw-bytes",0),num("demuxer-cache-duration",0)}
    for i,value in ipairs(values) do
        local series=s.history[i]
        series[#series+1]=value
        if #series>40 then table.remove(series,1) end
    end
end
local function drawStats()
    local keys=s.stats=="keys"
    if not keys then sampleStats() end
    local rows=keys and s.help or s.statRows
    local w=min(W-20,keys and 560 or 620)
    local rh=keys and 26 or min(16,(H-78)/#rows)
    local visible=keys and min(#rows,max(1,floor((H-110)/rh))) or #rows
    local h=visible*rh+49
    region("statsbox",10,10,w,h)
    box(10,10,w,h,6,"101010",.77)
    for i,v in ipairs({{"stats","Stats for nerds"},{"keys","Keyboard shortcuts  ?"}}) do
        local x=i==1 and 18 or 140
        local len=i==1 and 116 or 160
        local over=region("tab"..i,x,15,len,29,function() s.stats=v[1] end,v[2],v[1])
        if over or s.stats==v[1] then box(x,16,len,27,6,white,.16) end
        label(x+len/2,29,v[2],12,5,true)
    end
    region("xstats",w-24,10,34,36,function() s.stats=false end,"Close","escape")
    icon("close",w-8,28,14)
    s.keyScroll=clamp(s.keyScroll or 0,0,#rows-visible)
    for i=1,visible do
        local row=rows[i+s.keyScroll]
        local y=49+rh*(i-.5)
        if keys then
            if i%2==0 then box(17,y-rh/2,w-15,rh,3,white,.06) end
            label(27,y,fit(row.desc,13,w-158),13,4)
            label(w-12,y,fit(row.key,12,127),12,6,true,"FFDEAC")
        else
            label(140,y,row[1],11.5,6,true)
            local series=row.chart and s.history[row.chart]
            if series and w>390 then
                local peak=1
                for _,v in ipairs(series) do peak=max(peak,v) end
                box(150,y-5,160,10,1,black,.43)
                for j,v in ipairs(series) do
                    local height=clamp(v/peak*10,.5,10)
                    box(150+(j-1)*4,y+5-height,4,height,0,row.chart==2 and "B3C965" or "D38E39")
                end
                label(w-10,y,row[2],11.5,6)
            else label(150,y,fit(row[2],11.5,w-165),11.5,4) end
        end
    end
    scrollBar(w+3,49,rh*visible,s.keyScroll,visible,#rows,"keyScroll")
end

local function chapterLoop(index,t,stop)
    if s.loop==index then
        mp.set_property("ab-loop-a","no")
        mp.set_property("ab-loop-b","no")
        s.loop=nil
    elseif stop>t then
        set("ab-loop-a",t)
        set("ab-loop-b",stop)
        s.loop=index
        seek(t)
    end
end
-- Exact critically damped motion in rows. Retain velocity between wheel
-- ticks, but stop immediately on reversal, a scrollbar grab or a resize.
local function scrollGrid(dt,pitch)
    local distance=s.offset-s.gridScroll
    if (s.drag and s.drag.scroll) or abs(distance)*pitch*scale<.5 then
        s.gridScroll,s.gridVelocity=s.offset,0
        return
    end
    local speed=s.gridVelocity or 0
    if speed*distance<0 then speed=0 end
    local rate=22
    dt=min(dt,1/30)
    local decay=math.exp(-rate*dt)
    -- Limit acceleration on large bursts without losing the destination.
    local travel=clamp(distance,-.55,.55)
    local step=(rate*travel-speed)*dt
    local remaining=(travel+step)*decay
    s.gridScroll=s.gridScroll+travel-remaining
    s.gridVelocity=(speed+rate*step)*decay
    if remaining*travel<=0 then s.gridScroll,s.gridVelocity=s.offset,0 end
end
-- Use the whole video as the backdrop. Rows scroll independently of the
-- opening animation, so the selected card stays in view after a resize.
local function drawGrid(dt)
    local count=#s.playlist
    local cols=gridColumns()
    local compact=H<340
    local pad,gap=W>=880 and 24 or 14,16
    local w=min((W-2*pad-(cols-1)*gap)/cols,(H-(compact and 108 or 145))*16/9)
    local h=round(w*9/16)
    local pitch=h+(compact and 66 or min(121,round(w*.3)))
    local top=min(round(H*.317),H-h-(compact and 55 or 78))
    local start=(W-cols*w-(cols-1)*gap)/2
    local rows=math.ceil(count/cols)
    local visible=max(1,(H-top-12)/pitch)
    s.gridFocus=clamp(s.gridFocus or 1,1,max(1,count))
    if s.gridCols~=cols or s.gridRows~=visible then
        s.gridCols,s.gridRows=cols,visible
        s.offset=clamp(floor((s.gridFocus-1)/cols),0,max(0,rows-visible))
        s.gridScroll,s.gridVelocity=s.offset,0
    end
    local limit=max(0,rows-visible)
    s.offset=clamp(s.offset,0,limit)
    if s.gridScroll>limit then s.gridScroll,s.gridVelocity=limit,0 end
    scrollGrid(dt,pitch)
    local progress=1-(1-s.grid)^3
    local slide=round((H+65)*(1-progress))
    local origin=top-round(s.gridScroll*pitch*scale)/scale
    local y0=max(min(top,compact and 52 or 72),origin)+slide
    local open=s.panel=="playlist"
    opacity=progress
    -- A single feathered edge avoids seams between bands at fractional DPI.
    box(0,0,W,H,0,black,.09)
    local blur=round(H*.17)
    local pad=blur*3
    events[#events+1]=fmt("{\\an7\\pos(%d,%d)\\bord0\\shad0\\blur%d%s\\p1}m 0 0 l %d 0 %d %d 0 %d",
        -pad,round(H*.36),blur,color(black,.925),W+2*pad,W+2*pad,H+pad,H+pad)
    local cy=y0-(compact and 26 or 40)
    local close=open and region("gridClose",W/2-22,cy-22,44,44,function() panel(nil) end,"Close","escape")
    dot(W/2,cy,compact and 16 or 20,black,close and .72 or .45)
    icon("down",W/2,cy,17)
    if count==0 then label(W/2,y0+26,"Playlist is empty",16,5,true) end
    local first=max(0,floor((y0-slide-origin)/pitch))*cols
    local last=min(count,math.ceil((H-origin)/pitch)*cols,first+19)
    local cells,hasCovers={},false
    local current=num("playlist-pos",-1)+1
    for j=first+1,last do
        local slot=j-1-first
        local x=round(start+(slot%cols)*(w+gap))
        local y=origin+slide+floor((j-1)/cols)*pitch
        local begin=#events+1
        local item=s.playlist[j]
        local active=j==current
        local hitTop=max(y,y0)
        local over=open and hitTop<H and region("entry"..j,x,hitTop,w,y+pitch-10-hitTop,function() playCard(j) end)
        local focus=s.gridKeyboard and s.gridFocus==j or (not s.gridKeyboard and over)
        if focus then box(x-3,y-3,w+6,h+6,11,white,.97) end
        box(x,y,w,h,8,"191919")
        local key=coverKey(item)
        local tile=thumbs.cache[key]
        cells[slot+1]=tile and tile.path or false
        if tile then
            tile.used,hasCovers=now,true
        else
            icon("play",x+w/2,y+h/2,32,white,.55)
            if key and not thumbs.failed[key] and not thumbs.coverRequest then thumbs.coverRequest=key end
        end
        local duration=active and s.duration or item.duration
        if tile and tile.stamp then
            local k=w/tile.w
            local cx,cy=x+w-(8+tile.badge/2)*k,y+h-20*k
            box(cx-tile.badge*k/2,cy-12*k,tile.badge*k,24*k,4*k,black,.82)
            label(cx,cy,tile.stamp,16*k,5,true)
        elseif not tile and duration and duration>0 then
            local stamp=timecode(duration)
            local tw=select(2,fit(stamp,13))+12
            box(x+w-tw-7,y+h-26,tw,20,4,black,.82)
            label(x+w-tw/2-7,y+h-16,stamp,13,5,true)
        end
        local name=clean(item.title or select(2,utils.split_path(item.filename)))
        local size=compact and 13 or 16
        local first=fit(name,size,w-6)
        local ty=y+h+(compact and 12 or 19)
        if not compact and first~=name then
            local split=first:sub(1,-4):match("^.*%s()") or #first-2
            label(x,ty,name:sub(1,split-1),size,4,true,white,1,true)
            ty=ty+20
            first=fit(name:sub(split),size,w-6)
        end
        label(x,ty,first,size,4,true,white,1,true)
        local meta=fmt("%d of %d",j,count)
        if active then
            box(x,ty+18,6,6,3,red)
            label(x+12,ty+21,"Now playing  ·  "..meta,13,4,true)
        else
            label(x,ty+21,meta,13,4,false,white,.72)
        end
        if y<y0 then
            local clip=fmt("{\\clip(0,%d,%d,%d)}",y0,W,H)
            for n=begin,#events do events[n]=clip..events[n] end
        end
    end
    if hasCovers then
        queueSheet(cells,cols,first/cols,start,origin+slide+first/cols*pitch,w,h,gap,pitch,y0)
    end
    if open and s.grid==1 then scrollBar(W-6,top,H-top-14,s.gridScroll,visible,rows,"offset") end
    opacity=1
end

local function scrollPanel(dt,pitch)
    local distance=s.offset-s.panelScroll
    if (s.drag and s.drag.scroll and s.drag.scroll.kind=="panel")
        or abs(distance)*pitch*scale<.5 then
        s.panelScroll,s.panelVelocity=s.offset,0
        return
    end
    local speed=s.panelVelocity or 0
    if speed*distance<0 then speed=0 end
    local rate=22
    dt=min(dt,1/30)
    local decay=math.exp(-rate*dt)
    local travel=clamp(distance,-.55,.55)
    local step=(rate*travel-speed)*dt
    local remaining=(travel+step)*decay
    s.panelScroll=s.panelScroll+travel-remaining
    s.panelVelocity=(speed+rate*step)*decay
    if remaining*travel<=0 then s.panelScroll,s.panelVelocity=s.offset,0 end
end
local function drawPanel(dt)
    local w=min(316,W-24)
    local x=W+12-(w+28)*s.dock
    local y=16
    local transcript=s.panel=="transcript"
    local chapters=s.panel=="chapters"
    local header=107
    local rh=chapters and 72 or 48
    local h=H-32
    region("dock",x,y,w,h)
    box(x,y,w,h,14,"222222",.99)
    label(x+17,y+28,"In this video",19,4,true)
    region("xdock",x+w-44,y,44,55,function() panel(nil) end,"Close","escape")
    icon("close",x+w-22,y+28,19)
    box(x,y+56,w,1,0,white,.15)
    do
        for i,t in ipairs({{"timeline","Timeline"},{"chapters","Chapters"},{"transcript","Transcript"}}) do
            local width=(w-40)/3
            local left=x+12+(i-1)*(width+8)
            local over=region("pane"..i,left,y+66,width,32,function() panel(t[1]) end,t[2],t[1])
            local selected=s.panel==t[1]
            box(left,y+66,width,32,8,white,selected and .95 or over and .2 or .11)
            label(left+width/2,y+82,t[2],13,5,true,selected and black or white)
        end
    end
    if transcript and now>=(s.linesAt or 0) then
        s.lines=native("sub-lines",{})
        s.linesAt=now+1
    end
    local list=transcript and s.lines or s.chapters
    local count=#list
    if s.panel=="timeline" then count=min(100,max(1,math.ceil(s.duration/30))) end
    local visible=min(19,max(1,floor((h-header-4)/rh)))
    s.offset=clamp(s.offset,0,count-visible)
    scrollPanel(dt,rh)
    local contentTop,contentBottom=y+header,y+h
    local current=chapterAt(s.time)
    if count==0 then
        label(x+w/2,y+header+32,transcript and "No text captions loaded" or "No chapters available",14,5,true)
        if transcript then
            label(x+w/2,y+header+58,"Select a text track in Subtitles/CC",13,5,false,white,.78)
            label(x+w/2,y+header+76,"or drop an SRT file onto mpv.",13,5,false,white,.78)
        end
    end
    local base=floor(s.panelScroll)
    for j=base+1,min(count,base+visible+1) do
        local item=list[j]
        local slot=j-base
        local cy=y+header+rh*(j-s.panelScroll-.5)
        local text,time,active
        if transcript then
            time=(item.start or 0)+num("sub-delay",0)
            text=item.text
            active=time<=s.time and s.time<(item["end"] or time+3)+num("sub-delay",0)
        elseif chapters then
            time,text,active=item.time,title(item,j),current==j
        else
            local step=s.duration/count
            time=(j-1)*step
            local k,c=chapterAt(time)
            text=c and title(c,k) or "Timeline"
            active=time<=s.time and s.time<time+step
        end
        local begin=#events+1
        local rowTop,rowBottom=max(cy-rh/2,contentTop),min(cy+rh/2,contentBottom)
        local over=rowBottom>rowTop and region("entry"..j,x,rowTop,w-10,rowBottom-rowTop,function()
            seek(time)
        end)
        if active or over then box(x,cy-rh/2,w-11,rh,0,white,over and .15 or .1) end
        if chapters then
            box(x+16,cy-28,100,56,6,"141414")
            local full=cy-rh/2>=contentTop-.5 and cy+rh/2<=contentBottom+.5
            if s.dock<1 or not full or not preview(40+slot,time,x+16,cy-28,100,56) then
                icon("play",x+66,cy,16,white,.5)
            end
            label(x+130,cy-13,fit(text,13,w-145),13,4,true)
            box(x+130,cy+3,62,22,3,"613B20",.98)
            label(x+161,cy+14,timecode(time),12,5,true,"FFB34C")
            if over or active or s.loop==j then
                local actionTop,actionBottom=max(cy,contentTop),min(cy+32,contentBottom)
                if actionBottom>actionTop then
                    region("share"..j,x+w-94,actionTop,38,actionBottom-actionTop,function() share(time) end,"Copy chapter time")
                end
                icon("share",x+w-75,cy+13,18)
                if actionBottom>actionTop then
                    region("loop"..j,x+w-55,actionTop,38,actionBottom-actionTop,function()
                        chapterLoop(j,time,list[j+1] and list[j+1].time or s.duration)
                    end,"Loop chapter")
                end
                icon("loop",x+w-36,cy+13,20,s.loop==j and red or white)
            end
        else
            label(x+13,cy,timecode(time),12,4,true,"FFB34C")
            local short=fit(text,13,w-94)
            if transcript and short~=clean(text) then
                local split=short:sub(1,-4):match("^.*%s()") or #short-2
                label(x+79,cy-8,clean(text):sub(1,split-1),13,4,active)
                label(x+79,cy+8,fit(clean(text):sub(split),13,w-94),13,4,active)
            else label(x+79,cy,short,13,4,active) end
        end
        local clip=fmt("{\\clip(%d,%d,%d,%d)}",round(x),round(contentTop),round(x+w),round(contentBottom))
        for n=begin,#events do events[n]=clip..events[n] end
    end
    scrollBar(x+w-6,y+header,visible*rh,s.panelScroll,visible,count,"panel")
end


local function button(id,ico,x,y,size,tip,fn,actionId,dt)
    local hover=region(id,x-size/2,y-size/2,size,size,fn or run(id),tip,actionId or id)
    local down=s.drag and s.drag.id==id
    if hover and not s.menu then dot(x,y,size*.45,white,down and .22 or .12) end
    local d=(down and .47 or hover and .59 or .55)*size
    if ico=="gear" then icon(ico,x,y,d,nil,nil,-45*s.spin)
    elseif ico=="auto" then switch(x,y,get("keep-open")~="always",true,"controls:auto",dt)
    else icon(ico,x,y,d) end
end
local pillOpacity=.3
local function drawBadges(limit,hide)
    if hide or not opts.badges or W<480 or #s.badges==0 then return end
    local size,height,pad,gap,iconSize,textGap=11,24,9,6,13,4
    local factor=tostring(opts.font or ""):lower():find("manrope",1,true) and .816 or .973
    local x,top,maxX=24,43,24+max(0,limit)
    for i,b in ipairs(s.badges) do
        if i>5 then break end
        local text=clean(b.text or "")
        local iconName=b.icon=="audio" and "volume" or b.icon=="subtitle" and "cc" or b.icon
        local path=iconName and (iconName=="volume" or iconName=="muted" or paths[iconName]) and iconName or nil
        if text~="" or path then
            local textW=text~="" and select(2,fit(text,size))*factor or 0
            local iconW=path and iconSize or 0
            local iconGap=iconW>0 and textW>0 and textGap or 0
            local pillW=pad*2+iconW+iconGap+textW
            if x+pillW>maxX then break end
            box(x,top,pillW,height,height/2,black,pillOpacity)
            local tx=x+pad
            if path then
                icon(path,tx+iconW/2,top+height/2,iconSize)
                tx=tx+iconW+iconGap
            end
            if textW>0 then label(tx,top+height/2,text,size,4,true) end
            x=x+pillW+gap
        end
    end
end
local function drawControls(dt)
    local y=H-28
    local fs=native("fullscreen")
    local pip=miniplayerActive()
    local wc=not fs and (not native("border") or pip)
    local topRight=W-30
    local titleLimit
    if wc then
        if pip then
            local px,pw,ph=W-188,104,34
            box(W-79,4,73,34,17,black,pillOpacity)
            button("quit","close",W-21,21,34,"Close")
            local hitH=max(44,48/scale)
            local hover=region("pip-exit",px,0,pw,hitH,toggleMiniplayer,"Exit miniplayer","pip")
            box(px,4,pw,ph,17,black,.55)
            if hover then box(px,4,pw,ph,17,white,.18) end
            icon("pipExit",px+20,21,19)
            label(px+36,21,"Exit PiP",13,4,true)
            button("minimize",nil,W-58,21,34,"Minimize",function() set("window-minimized",true) end)
            box(W-65,21,14,2,1,white)
            titleLimit=px-36
        else
            box(W-117,4,110,34,17,black,pillOpacity)
            button("quit","close",W-21,21,34,"Close")
            button("theater","screen",W-59,21,31,native("window-maximized") and "Restore" or "Maximize")
            button("minimize",nil,W-97,21,34,"Minimize",function() set("window-minimized",true) end)
            box(W-104,21,14,2,1,white)
            topRight=W-140
            titleLimit=topRight-63
        end
    end
    if not s.stats then
        local size=W<700 and 16 or 20
        local limit=max(1,titleLimit or (topRight-63))
        local titleText,titleWidth=fit(get("media-title",""),size,limit)
        if titleWidth>=limit then titleText,titleWidth=fit(titleText,size) end
        -- Libass renders Manrope smaller than the em estimate; keep the pill tight.
        local fontName=tostring(opts.font or ""):lower()
        titleWidth=titleWidth*(fontName:find("manrope",1,true) and .816 or .973)
        if titleWidth>0 then
            local padX=max(8,size*.45)
            local pillH=34
            box(24-padX,4,titleWidth+padX*2,pillH,17,black,pillOpacity)
            label(24,21,titleText,size,4,true,white,1,true)
        end
        drawBadges(limit,pip)
    end

    local playing=not native("pause")
    local ended=native("eof-reached")
    dot(32,y,20,black,pillOpacity)
    button("play",ended and "replay" or playing and "pause" or "play",32,y,40,ended and "Replay" or playing and "Pause" or "Play")
    local x=84
    if #s.playlist>1 and W>=545 then
        box(60,y-20,104,40,20,black,pillOpacity)
        button("prev","prev",88,y,40,num("playlist-pos",0)==0 and "Restart video" or "Previous video")
        button("next","next",136,y,40,"Next video")
        x=196
    end
    s.volLeft=x-20
    local ext=72*s.vol
    local muted=native("mute")
    local level=muted and 0 or num("volume",0)
    local value=clamp(level/volumeLimit(),0,1)
    box(x-20,y-20,40+ext,40,20,black,pillOpacity)
    button("mute",value==0 and "muted" or "volume",x,y,40,muted and "Unmute" or "Mute")
    s.slider=x+20
    if ext>2 then
        local length=ext*2/3
        box(s.slider,y-1,length,2,1,white,.4)
        box(s.slider,y-1,length*value,2,1,white)
        if s.previousMax then
            box(s.slider+length/2,y-1,length*(value-.5),2,1,red)
            box(s.slider+length/2-1,y-3,2,6,1,white)
        end
        dot(s.slider+length*value,y,6*s.vol,white)
        region("volume",s.slider,y-20,ext,40,nil,round(level).."%","volume")
    end
    -- Visual order, left to right: content actions, playback toggles,
    -- speed/settings, then window controls.
    local right={}
    if W>565 then right[#right+1]="auto" end
    if W>660 then right[#right+1]="shot" end
    if W>620 then right[#right+1]="chapters" end
    if W>420 then right[#right+1]="cc" end
    right[#right+1]="speed"
    right[#right+1]="settings"
    right[#right+1]="pip"
    if not fs and W>=680 then right[#right+1]="theater" end
    right[#right+1]="full"
    if W>=820 then right[#right+1]="context" end
    -- Keep 28 units at both ends, including when the 38-wide toggle is first.
    local first=W-40-48*(#right-1)
    local left=first-28
    box(left,y-20,W-left-12,40,20,black,pillOpacity)
    for i,id in ipairs(right) do
        local cx=first+48*(i-1)
        if id=="speed" then
            local val=num("speed",1)
            local hover=region("speed",cx-20,y-20,40,40,function() toggleMenu("speed") end,
                "Playback speed  ·  "..fmt("%g×",val),"speed")
            local down=s.drag and s.drag.id=="speed"
            if hover and not s.menu then dot(cx,y,18,white,down and .22 or .12) end
            local text=fmt("%g×",val)
            -- Match the 22 px toolbar icons, shrinking longer values only as
            -- needed to stay inside the 48 px button slot.
            local size=22
            local _,tw=fit(text,size)
            if tw>38 then size=size*38/tw end
            label(cx,y,text,size,5,true)
            if abs(val-1)>.001 then box(cx-10,y+12,20,2,1,red) end
        else
            local ico=({full=fs and "exit" or "full",settings="gear",chapters="list",shot="camera",context="more"})[id] or id
            if id=="pip" and miniplayerActive() then ico="pipExit" end
            local tip=({full=fs and "Exit full screen" or "Full screen",settings="Settings",
                pip=miniplayerActive() and "Exit miniplayer" or "Miniplayer",
                theater=native("window-maximized") and "Exit theater mode" or "Theater mode",
                cc="Subtitles/CC",auto="Autoplay is "..(get("keep-open")=="always" and "off" or "on"),
                chapters="In this video",shot="Save screenshot",context="More options"})[id]
            button(id,ico,cx,y,40,tip,nil,nil,dt)
            if id=="settings" and num("height",0)>=720 then
                box(cx+6,y-12,14,9,2,red)
                label(cx+13,y-7.5,num("height",0)>=2160 and "4K" or "HD",7,5,true)
            end
            if id=="cc" and num("sid") and native("sub-visibility") then box(cx-10,y+12,20,2,1,red) end
            if id=="pip" and miniplayerActive() then box(cx-10,y+12,20,2,1,red) end
        end
    end
    x=x+28+ext
    local tc=s.duration>0 and ((s.remaining and "−"..timecode(s.duration-s.time) or timecode(s.time)).." / "..timecode(s.duration)) or timecode(s.time)
    local _,tw=fit(tc,14)
    tw=tw+30
    if x+tw>left-8 then tc=timecode(s.time) tw=78 end
    if x+tw<=left-8 then
        box(x,y-20,tw,40,20,black,pillOpacity)
        label(x+tw/2,y,tc,14,5,true)
        region("time",x,y-20,tw,40,function() s.remaining=not s.remaining end,"Toggle remaining time")
        x=x+tw+8
    end
    local mid=W/2
    local i,c=chapterAt(s.time)
    if #s.chapters>0 and left-x>87 then
        local text,len=fit(c and title(c,i) or "Chapters",13,min(215,left-x-55))
        box(x,y-20,len+47,40,20,black,pillOpacity)
        label(x+16,y,text,13,4,true)
        icon("right",x+len+31,y,13)
        region("chapters",x,y-20,len+47,40,run("chapters"),"Chapters","chapters")
        x=x+len+55
    end
    if x<mid-20 and mid+20<left then
        dot(mid,y,20,black,.27)
        button("playlist","up",mid,y,38,"More videos")
    end
    if wc and not native("window-maximized") then
        local resizing=s.drag and s.drag.id and s.drag.id:match("^resize")
        local hovering=hot and hot.id and hot.id:match("^resize")
        icon("grip",W-12,H-12,16,white,(resizing or hovering) and .92 or .48)
        region("resizeE",W-7,54,7,H-54-16,nil,"Drag to resize width","resize")
        region("resizeS",0,H-7,W-16,7,nil,"Drag to resize height","resize")
        region("resizeSE",W-16,H-16,16,16,nil,"Drag to resize","resize")
    end
end
local function drawTooltip()
    if not hot or not hot.tip or s.drag or now-s.hoverAt<.22 then return end
    local key=opts.showShortcutTooltip and s.hints[hot.action]
    if s.menu and not key then return end
    local text,w=fit(hot.tip,13,W-106)
    local _,kw=fit(key,12)
    kw=key and kw+12 or 0
    if opts.thumbnails and not s.menu and (hot.id=="prev" or hot.id=="next") then
        local j=num("playlist-pos",0)+(hot.id=="next" and 2 or 0)
        local item=s.playlist[j]
        if item and item.filename then
            local left=clamp(hot.x-42,12,W-318)
            local top=H-151
            box(left,top,306,72,10,black,.73)
            local cover=coverKey(item)
            if not cover or not preview(40,nil,left+8,top+8,100,56,cover) then icon("play",left+58,top+36,18,white,.6) end
            label(left+120,top+22,text,13,4,true)
            if key then label(left+294,top+22,key,12,6,false,white,.8) end
            local name=item.title or select(2,utils.split_path(item.filename))
            label(left+120,top+47,fit(name,13,178),13,4)
            return
        end
    end
    local width=w+kw+20
    local x=clamp(hot.x+hot.w/2-width/2,6,W-width-6)
    local y=hot.y<45 and hot.y+hot.h+20 or hot.y-21
    if hot.y>=H-49 then y=H-83 end
    if s.menu and key then y=clamp(y,20,H-20) end
    box(x,y-14,width,28,7,black,.62)
    label(x+8,y,text,13,4,true)
    if key then
        box(x+width-kw-6,y-9,kw,18,4,white,.34)
        box(x+width-kw-5,y-8,kw-2,16,3,"191919",.93)
        label(x+width-kw/2-6,y,key,12,5,true)
    end
end
local function scrubTime()
    if s.drag and s.drag.id=="seek" then return s.drag.t end
    return clamp((X-12)/(W-24),0,1)*s.duration
end
local function loadingDots(x,y,d)
    for i=-1,1 do
        local wave=math.sin(now*6.5-(i+1)*.85)
        dot(x+i*d*.3,y+wave*d*.16,d*.10,white,.34+.54*(.5+.5*wave))
    end
end
local function drawPreview(t)
    local fine=s.drag and s.drag.fine
    local w=min(240,W-40,(H-160)*1.6)
    local h=min(w/clamp(num("video-out-params/aspect",16/9),.55,3),H-166,185)
    local x=clamp(X,w/2+12,W-w/2-12)
    local y=H-113
    local i,c=chapterAt(t)
    local text=timecode(t)..(opts.showChapterTooltip and c and "   "..title(c,i) or "")
    local str,len=fit(text,13,W-52)
    local cx=clamp(x,len/2+19,W-len/2-19)
    box(cx-len/2-15,y-16,len+30,32,16,black,.67)
    label(cx,y,str,13,5,true)
    local top=y-h-25
    if h>35 and s.source and opts.thumbnails and not thumbs.failed[frameKey(t)] then
        local ready=preview(40,t,x-w/2,top,w,h)
        if ready then
            box(x-w/2-1.5,top-1.5,w+3,h+3,min(w,h)*.06+1.5,white)
        else
            box(x-w/2,top,w,h,8,black,.68)
            loadingDots(x,y-h/2-25,22)
            s.previewBusyUntil=now+.12
        end
    else top=y-16 end
    if fine then
        label(x,top-14,"Precise seeking   ·   10× finer",12,5,true,white,1,true)
    else
        local text,tw=fit("Pull up for precise seeking",12,W-40)
        local d,gap=14,5
        local left=x-(d+gap+tw)/2
        icon("up",left+d/2,top-14,d,white,1)
        label(left+d+gap,top-14,text,12,4,true,white,1,true)
    end
end
local function drawTimeline(skipOnly)
    local y=H-59
    local width=W-24
    if s.duration<=0 then box(12,y-2,width,4,2,white,.24) return end
    local function pos(t) return 12+width*clamp(t/s.duration,0,1) end
    local over=not skipOnly and region("seek",6,y-13,W-12,24)
    local dragging=s.drag and s.drag.id=="seek"
    local previewing=(over or dragging) and not s.menu and not s.panel and (not s.drag or dragging)
    local t=scrubTime()
    local played=pos(dragging and t or (s.pendingSkip and s.skip.target) or s.time)
    local hover=previewing and pos(t) or 0
    local function segment(a,b)
        local h=4+s.seek*((hover>=a and hover<=b+4) and 6 or 2)
        local function bar(l,r,c,alpha)
            l,r=max(a,l),min(b,r)
            if l<r then box(l,y-h/2,r-l,h,min(2,h/2),c,alpha) end
        end
        bar(a,b,"272727",.65)
        for _,range in ipairs(s.ranges or {}) do bar(pos(range.start),pos(range["end"]),white,.31) end
        bar(a,hover,white,.37)
        bar(a,played,red,1)
    end
    local prev=12
    for _,c in ipairs(s.chapters) do
        local x=pos(c.time)
        if x-prev>8 and x<W-17 then segment(prev,x-2) prev=x+2 end
    end
    segment(prev,W-12)
    local age=s.skip and now-s.skip.at or 1
    if age<.8 then
        local save=opacity
        opacity=opacity*min(1,(.8-age)*5)
        local value=fmt("%+g",s.skip.amount)
        local w=max(36,16+#value*9)
        local cx=clamp(played,6+w/2,W-6-w/2)
        local r=16+3*math.sin(min(1,age*5)*math.pi)
        box(cx-w/2,y-r,w,2*r,r,red)
        label(cx,y,value,13,5,true)
        opacity=save
    else dot(played,y,6+s.seek*4,red) end
    if previewing then drawPreview(t) end
end
local function drawSkipFeedback()
    local k=s.skip
    if not k then return end
    local outAge=now-k.at
    if outAge>=.8 then return end
    local inAge=now-(k.born or k.at)
    local fade=min(1,min(inAge/.08,(.8-outAge)/.2))
    local alpha=opacity
    opacity=alpha*fade
    local d=clamp(min(W,H)*.19,84,132)
    local pop=1-(1-clamp(inAge/.14,0,1))^3
    local pulse=1+.045*math.sin(min(1,outAge/.15)*math.pi)
    local r=d*.5*(.88+.12*pop)*pulse
    local cx=W/2
    local cy=max(118,min(H*.46,H-142))
    local forward=k.amount>0
    local secs=abs(k.amount)
    local text=fmt(secs==1 and "%g second" or "%g seconds",secs)
    local slide=(1-pop)*(forward and 5 or -5)
    dot(cx+slide,cy,r,black,.64)
    icon(forward and "ff" or "rewind",cx+slide,cy-r*.18,r*.68)
    label(cx+slide,cy+r*.34,text,clamp(r*.28,11,15),5,true)
    opacity=alpha
end
local function drawFlash()
    local f=s.flash
    if not f then return end
    local age=now-f.at
    if age>.8 then s.flash=nil return end
    opacity=min(1,(.8-age)*3)
    if f.text=="" then
        local r=33+min(1,age*2)*13
        dot(W/2,H/2,r,black,.57)
        icon(f.icon,W/2,H/2,r)
    else
        local str,w=fit(f.text,15,W-85)
        w=w+(f.icon and 65 or 34)
        box((W-w)/2,54,w,39,19,black,.73)
        if f.icon then icon(f.icon,(W-w)/2+23,73,21) end
        label(W/2+(f.icon and 13 or 0),73,str,15,5,true)
    end
    opacity=1
end


-- mpv otherwise cancels the left button as soon as a slider drag crosses
-- the window drag threshold. Start native dragging only on empty video.
local builtinDrag=native("input-builtin-dragging")
if builtinDrag then set("input-builtin-dragging",false) end
-- Pointer capture is kept until release, even when leaving a slider.
local function pointer()
    X,Y=s.mx/scale,s.my/scale
    for j=#hits,1,-1 do
        local r=hits[j]
        if inside(r.x,r.y,r.w,r.h) then return r end
    end
end
local function dragMove(r)
    if r.id=="volume" then
        volume(volumeLimit()*(X-s.slider)/48)
    elseif r.id=="rowSpeed" then
        speed(sliderSpeed(clamp((X-r.x-10)/(r.w-20),0,1)))
    elseif r.id=="seek" then
        local fine=Y<H-108
        if fine~=r.fine then r.fine,r.anchor,r.anchorTime=fine,X,r.t end
        if fine then
            r.t=clamp(r.anchorTime+(X-r.anchor)*s.duration/(10*(W-24)),0,s.duration)
        else r.t=clamp((X-12)/(W-24),0,1)*s.duration end
    elseif r.scroll then
        local b=r.scroll
        if b.kind=="offset" and s.panel=="playlist" then
            -- Hold the point where the user grabbed the thumb. Clicks
            -- outside it still center the thumb at the pointer.
            if not b.grab then
                b.grab=Y>=b.top and Y<=b.top+b.h and Y-b.top or b.h/2
            end
            local pos=clamp((Y-b.y-b.grab)/max(1,b.range),0,1)*b.count
            s.offset,s.gridScroll,s.gridVelocity=pos,pos,0
            s.gridFocus=round(pos)*s.gridCols+1
        elseif b.kind=="panel" then
            if not b.grab then
                b.grab=Y>=b.top and Y<=b.top+b.h and Y-b.top or b.h/2
            end
            local pos=clamp((Y-b.y-b.grab)/max(1,b.range),0,1)*b.count
            s.offset,s.panelScroll,s.panelVelocity=pos,pos,0
        else s[b.kind]=round(clamp((Y-b.y-b.h/2)/max(1,b.range),0,1)*b.count) end
    elseif r.id=="resizeE" or r.id=="resizeS" or r.id=="resizeSE" then
        if not r.rw then
            r.rw,r.rh=mp.get_osd_size()
            r.mx,r.my=s.mx,s.my
            r.lastW,r.lastH=r.rw,r.rh
        end
        if r.rw and r.rh then
            local mx,my=s.mx,s.my
            local nw=r.rw+(r.id~="resizeS" and (mx-r.mx) or 0)
            local nh=r.rh+(r.id~="resizeE" and (my-r.my) or 0)
            nw,nh=round(max(320,nw)),round(max(180,nh))
            if nw~=r.lastW or nh~=r.lastH then
                r.lastW,r.lastH=nw,nh
                mp.set_property("geometry",fmt("%dx%d",nw,nh))
            end
        end
    elseif r.id=="video" and not r.fast and (abs(X-r.x)>5 or abs(Y-r.y)>5) then
        s.drag=nil
        if builtinDrag and not native("fullscreen") and native("window-dragging") then cmd("begin-vo-dragging") end
    end
end
local function move()
    s.mx,s.my=mp.get_mouse_pos()
    s.mouseMoved=true
    s.gridKeyboard=false
    wake()
    if not W then return end
    pointer()
    if s.drag then dragMove(s.drag) end
end
local function leave()
    s.mx,s.my=-100,-100
    if not native("pause") then s.last=0 end
end
local function cancelClick()
    if s.click then s.click:kill() s.click=nil end
end
local function release(cancel)
    local r=s.drag
    s.drag=nil
    if not r then return end
    if r.fast then set("speed",r.fast) s.flash=nil return end
    if r.id=="seek" then
        if not cancel then seek(r.t) end
        set("pause",r.paused)
        if r.scrubbing then
            set("user-data/youtube_layout/scrubbing",false)
            r.scrubbing=nil
        end
    elseif cancel then return
    elseif r.id=="video" then
        cancelClick()
        s.click=mp.add_timeout(max(.2,num("input-doubleclick-time",300)/1000+.025),function() s.click=nil togglePlay() end)
    elseif r.fn and inside(r.x,r.y,r.w,r.h) then r.fn() end
end
local function left(e)
    if not W or not s.loaded then return end
    local r=pointer()
    wake()
    if e.event=="up" then release(e.canceled) return end
    if e.event~="down" and e.event~="press" then return end
    if s.menu and (not r or not (r.id:match("^row") or r.id=="menu" or r.id=="back" or r.id=="scroll")) then
        menu(nil)
        return
    end
    if not r and s.panel then panel(nil) return end
    if not r then r={id="video",x=X,y=Y,start=clock()} end
    if r.id=="seek" then
        r.paused=native("pause")
        r.fine=false
        if not r.paused then
            r.scrubbing=true
            set("user-data/youtube_layout/scrubbing",true)
        end
        set("pause",true)
    end
    s.drag=r
    dragMove(r)
    if e.event=="press" then release() end
end
local function doubleClick()
    if not W then return end
    cancelClick()
    local r=pointer()
    if s.drag then release(true) end
    if not r and not s.menu and not s.panel then run("full")() end
end
local function wheel(dir,amount)
    if not W then return end
    local r=pointer()
    wake()
    if s.menu=="speed" then changeSpeed(dir*SPEED.fine)
    elseif s.menu then
        s.focus=nil
        s.page=max(0,s.page-dir)
    elseif s.stats=="keys" and inside(10,10,min(W-20,560),H-35) then s.keyScroll=max(0,s.keyScroll-3*dir)
    elseif s.panel=="playlist" then
        s.gridKeyboard=false
        local cols=s.gridCols or gridColumns()
        local limit=max(0,math.ceil(#s.playlist/cols)-(s.gridRows or 1))
        local step=clamp(opts.playlistScrollStep,.01,1)
        s.offset=clamp(s.offset-dir*step*(amount or 1),0,limit)
        s.gridFocus=round(s.offset)*cols+1
    elseif s.panel and X>W-344 then s.offset=max(0,s.offset-dir)
    elseif r and r.id=="seek" then skip(dir*opts.skipBy)
    else adjustVolume(dir) end
end
local function rightClick()
    if not W then return end
    pointer()
    if s.menu then menu(nil) else menu("context",X,Y) end
end
mp.add_forced_key_binding("MOUSE_MOVE","move",move)
mp.add_forced_key_binding("MOUSE_LEAVE","leave",leave)
mp.add_forced_key_binding("MBTN_LEFT","left",left,{complex=true})
mp.add_forced_key_binding("MBTN_LEFT_DBL","double",doubleClick)
mp.add_forced_key_binding("MBTN_RIGHT","context-menu",rightClick)
local function wheelHandler(dir)
    return function(e)
        if e.event=="press" or e.event=="down" then wheel(dir,e.scale) end
    end
end
mp.add_forced_key_binding("WHEEL_UP","wheel-up",wheelHandler(1),{complex=true,scalable=true})
mp.add_forced_key_binding("WHEEL_DOWN","wheel-down",wheelHandler(-1),{complex=true,scalable=true})

local function animate(n,on,dt,duration)
    return clamp(n+(on and dt or -dt)/duration,0,1)
end
local function setMargin(v)
    if v~=s.margin then
        if not s.margin then s.baseMargin=num("video-margin-ratio-right",0) end
        set("video-margin-ratio-right",max(v,s.baseMargin))
        s.margin=v
    end
end
-- Use the offset rather than sub-pos so saved positions and styled ASS
-- subtitles retain the user's original alignment. The property is integer
-- valued, so step it every frame for a short eased glide instead of a jump.
local function liftCaptions(amount,dt)
    local target=0
    if amount and amount>0 and num("sid") and native("sub-visibility") then
        target=(720*84/max(1,H))*amount
    end
    local current=s.liftAnim or 0
    if dt then
        if abs(target-current)<.35 then current=target
        else current=current+(target-current)*(1-math.exp(-dt/.06)) end
    else current=target end
    s.liftAnim,s.liftBusy=current,current~=target
    local offset=round(current)
    if offset==(s.lift or 0) then return end
    local base=num("sub-margin-y-offset",0)-(s.lift or 0)
    if set("sub-margin-y-offset",base+offset) then s.lift=offset end
end
local function render()
    now=clock()
    local w,h=mp.get_osd_size()
    if not w or w<1 or h<1 or not s.loaded then return end
    local dt=min(.1,now-s.frame)
    s.frame=now
    scale=min(w/355,h/213,clamp(min(w/1280,h/720),.84,3.5)*clamp(opts.scale,.5,2))
    W,H=round(w/scale),round(h/scale)
    X,Y=s.mx/scale,s.my/scale
    s.duration=num("duration",0)
    s.time=num("time-pos",0)
    local drag=s.drag and s.drag.id
    if drag=="video" and not s.fast and not s.drag.fast and not native("pause") and now-s.drag.start>.5 then
        s.drag.fast=num("speed",1)
        set("speed",2)
    end
    if s.fast or (s.drag and s.drag.fast) then flash("2×","next") end
    local lower=Y>H-127 and X>=0 and X<=W
    pollWorker()
    -- Give playback priority over speculative preview decoding during seeks.
    if opts.thumbnails and s.source and not s.panel and not s.menu and not native("seeking") and
        ((opts.preloadThumbnails and ((not thumbs.warmed and s.duration>0) or s.mouseMoved))
        or (lower and not s.wasLower)) then
        startWorker()
        thumbs.warmed=true
    end
    s.mouseMoved=false
    s.wasLower=lower
    local paused=native("pause")
    local visible=not s.panel and (s.menu or drag or now-s.last<(paused and opts.pauseHideDelay or opts.hideDelay)
        or (not paused and (lower or (Y>=0 and Y<54))))
    -- A finished cover sets refresh to zero even while the UI is idle.
    local restingGrid=s.panel=="playlist" and s.grid==1 and s.gridScroll==s.offset
    local idle=restingGrid or (not s.panel and ((not visible and s.fade==0) or (s.fade==1 and visible and paused)))
    if idle and not drag and not s.menu and not s.stats and not s.flash
        and not s.skip and not s.margin and not s.liftBusy and not (thumbs.worker and thumbs.worker.key)
        and not switchesAnimating() and now>=(s.previewBusyUntil or 0)
        and now-s.last>.55 and now<(s.refresh or 0) and W==overlay.res_x and H==overlay.res_y then return end
    events,hits,hot,thumbs.wanted,thumbs.coverRequest={},{},nil,{},nil
    s.refresh=now+.12
    s.fade=animate(s.fade,visible,dt,.18)
    do
        local t=(not s.panel) and s.fade or 0
        liftCaptions(t*t*(3-2*t),dt)
    end
    local side=s.panel and s.panel~="playlist"
    s.grid=side and 0 or animate(s.grid,s.panel=="playlist",dt,s.panel and .32 or .23)
    s.dock=animate(s.dock,side,dt,.2)
    -- Reconfiguring the video scaler every animation frame can block the
    -- VO on high-quality profiles. Slide the panel over one stable resize.
    if side then setMargin(min(.66,344/W))
    elseif s.margin then setMargin(0) s.margin=nil end
    s.spin=animate(s.spin,s.menu=="settings",dt,.2)
    s.seek=animate(s.seek,(inside(6,H-72,W-12,24) and not s.menu) or drag=="seek",dt,.12)
    s.vol=animate(s.vol,drag=="volume" or (not s.menu and inside(s.volLeft or 64,H-52,43+72*s.vol,48)),dt,.15)
    if (s.fade>0 or s.stats or s.panel) and now>=(s.readKeys or 0) then readBindings() end
    if s.skip and not s.pendingSkip and now-s.skip.at>=.8 then s.skip=nil end
    local skipping=s.skip~=nil
    if s.fade>0 and not s.panel and s.grid==0 then
        opacity=s.fade
        for i=0,15 do
            box(0,H-(i+1)*9,W,9,0,black,.10*(1-i/16)^2)
            box(0,i*6,W,6,0,black,.08*(1-i/16)^2)
        end
        drawControls(dt)
        if now>=(s.readCache or 0) then
            s.ranges=native("demuxer-cache-state/seekable-ranges",{})
            s.readCache=now+.35
        end
        if skipping then opacity=1 end
        drawTimeline(false)
    elseif skipping and not s.panel then opacity=1 drawTimeline(true) end
    opacity=1
    drawSkipFeedback()
    if s.grid>0 then drawGrid(dt) elseif side then drawPanel(dt) end
    if s.stats then drawStats() end
    if s.menu then drawMenu(dt) end
    local id=hot and hot.id
    if id~=s.hover then s.hover,s.hoverAt=id,now end
    drawTooltip()
    drawFlash()
    local data=table.concat(events,"\n")
    -- Submit the bitmap and labels back to back. Starting a decoder between
    -- them can leave the titles one frame behind the moving covers.
    syncThumbs()
    if overlay.data~=data or overlay.res_x~=W or overlay.res_y~=H then
        overlay.res_x,overlay.res_y,overlay.data=W,H,data
        overlay:update()
    end
    if thumbs.coverRequest and not thumbs.job then decode(thumbs.coverRequest) end
    preloadCovers()
end

local function cleanup(keepCovers)
    cancelSkip()
    space({event="up",canceled=true})
    cancelClick()
    release(true)
    flushThumbs(keepCovers)
    liftCaptions(false)
    if s.margin then setMargin(0) s.margin=nil end
    s.loaded,s.menu,s.panel,s.loop,s.skip,s.flash,s.lines,s.source=nil,nil,nil,nil,nil,nil,nil,nil
    s.menuRows,s.menuRowsAt,s.rows=nil,0,nil
    s.badges={}
    s.ranges,s.readCache={},0
    s.wasLower=nil
    s.grid,s.dock=0,0
    s.ccOptions,s.ccPending=nil,nil -- mpv resets file-local options at end-file.
    overlay:remove()
    overlay.data=""
    hits={}
end
mp.register_event("file-loaded",function()
    s.loaded=true
    applyAudioNormalization(audioNormModes.selected)
    local sid=num("sid")
    if sid and get("file-local-options/sid")=="auto" then
        local preferred=dialogueTrack(native("track-list",{}),sid)
        if preferred~=sid then set("file-local-options/sid",preferred) end
    end
    captionCodecChanged()
    s.history,s.nextSample={{},{},{}},0
    s.duration,s.time=num("duration",0),num("time-pos",0)
    local path=get("path","")
    if num("vid") and not native("current-tracks/video/image") then
        if not path:find("://",1,true) and utils.file_info(path) then
            s.source=mp.command_native({"normalize-path",path})
        end
    end
    wake()
end)
mp.register_event("end-file",function() cleanup(true) end)
mp.observe_property("idle-active","bool",function(_,idle) if idle then flushThumbs() end end)
mp.register_event("shutdown",function()
    if s.previousMax then set("volume-max",s.previousMax) end
    if builtinDrag then set("input-builtin-dragging",true) end
    cleanup()
end)
mp.observe_property("pause","bool",wake)
mp.observe_property("user-data/pip/on","bool",wake)
mp.observe_property("current-tracks/sub/codec","string",captionCodecChanged)
mp.observe_property("sid","string",function() s.linesAt=0 s.menuRows=nil end)
mp.observe_property("chapter-list","native",function(_,v) s.chapters=v or {} end)
mp.observe_property("playlist","native",function(_,v)
    s.playlist=v or {}
    thumbs.queue=nil
    s.refresh=0
end)
mp.observe_property("track-list","native",function(_,v) s.tracks=v or {} s.menuRows=nil end)
mp.observe_property("user-data/youtube_badges/list","native",function(_,value)
    local badges={}
    if type(value)=="table" then
        for _,b in ipairs(value) do
            if type(b)=="table" and (type(b.text)=="string" or type(b.icon)=="string") then
                badges[#badges+1]={icon=type(b.icon)=="string" and b.icon or nil,text=type(b.text)=="string" and b.text or ""}
                if #badges>=5 then break end
            end
        end
    end
    s.badges=badges
    wake()
end)
mp.register_script_message("osc-chapterlist",run("chapters"))
mp.register_script_message("osc-playlist",run("playlist"))
mp.register_script_message("osc-tracklist",run("settings"))
mp.register_script_message("osc-stats",run("stats"))
mp.register_script_message("osc-audio-normalization-cycle",cycleAudioNormalization)
mp.register_script_message("osc-toggle-skip-silence",skipSilence.toggle)
mp.register_script_message("osc-skip",function(value)
    local delta=tonumber(value)
    if delta and delta~=0 then skip(delta) end
end)
mp.register_script_message("osc-speed-down",function() changeSpeed(-SPEED.step,true) end)
mp.register_script_message("osc-speed-up",function() changeSpeed(SPEED.step,true) end)
mp.register_script_message("osc-speed-fine-down",function() changeSpeed(-SPEED.fine,true) end)
mp.register_script_message("osc-speed-fine-up",function() changeSpeed(SPEED.fine,true) end)
mp.register_script_message("osc-message",function(text) flash(text) end)
mp.register_script_message("osc-show",wake)
mp.register_script_message("osc-hide",function() s.last=0 end)
mp.set_property_native("user-data/youtube_layout/ready",true)
mp.add_periodic_timer(1/60,render)
