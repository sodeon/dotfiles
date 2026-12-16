-- Cycle color metadata overrides for mistagged HDR / Log videos (zero-copy with vo=gpu-next)
-- Usage in input.conf:
--   ctrl+c script-message cycle-color-fix

local mp = require("mp")

local modes = {
    { name = "Off (Original)",         vf = nil, tone_mapping = nil },
    { name = "HLG (BT.2020)",          vf = "format=colormatrix=bt.2020-ncl:primaries=bt.2020:gamma=hlg",          tone_mapping = "spline" },
    { name = "HDR10 PQ (BT.2020)",     vf = "format=colormatrix=bt.2020-ncl:primaries=bt.2020:gamma=pq:sig-peak=3", tone_mapping = "spline" },
    -- { name = "S-Log2 (S-Gamut)",       vf = "format=primaries=s-gamut:gamma=s-log2",                               tone_mapping = nil },
    -- { name = "V-Log (V-Gamut)",        vf = "format=primaries=v-gamut:gamma=v-log",                                tone_mapping = nil },
}

local idx = 1
local orig_tone_mapping = nil

local function apply_mode(mode, silent)
    mp.commandv("vf", "remove", "@colorfix")

    if mode.vf then
        if orig_tone_mapping == nil then
            orig_tone_mapping = mp.get_property("tone-mapping")
        end
        if mode.tone_mapping then
            mp.set_property("tone-mapping", mode.tone_mapping)
        elseif orig_tone_mapping ~= nil then
            mp.set_property("tone-mapping", orig_tone_mapping)
        end
        mp.commandv("vf", "add", "@colorfix:" .. mode.vf)
    else
        if orig_tone_mapping ~= nil then
            mp.set_property("tone-mapping", orig_tone_mapping)
            orig_tone_mapping = nil
        end
    end

    if not silent then
        mp.osd_message("Color Fix: " .. mode.name, 2.5)
    end
end

mp.register_script_message("cycle-color-fix", function()
    idx = (idx % #modes) + 1
    apply_mode(modes[idx], false)
end)

-- Reset override automatically when opening a new file so normal SDR videos aren't affected
mp.register_event("start-file", function()
    if idx ~= 1 then
        idx = 1
        apply_mode(modes[1], true)
    end
end)
