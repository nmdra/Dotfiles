local function chapter_seek(direction)
    local chapters = mp.get_property_number("chapters") or 0
    local chapter = mp.get_property_number("chapter") or 0

    if chapter + direction < 0 then
        mp.command("playlist_prev")
    elseif chapter + direction >= chapters then
        mp.command("playlist_next")
    else
        mp.commandv("add", "chapter", direction)
    end
end

mp.add_key_binding("PGUP", "chapter_next", function() chapter_seek(1) end)
mp.add_key_binding("PGDWN", "chapter_prev", function() chapter_seek(-1) end)
