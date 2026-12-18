-- Minimal volume widget: percentage only; shows mute icon ONLY when muted
local look = require("../lib/look")
local audio = require("../lib/audio")

function render(ctx)
    local m = audio.state(ctx)
    local scale = look.scale(ctx)
    local props = {
        pad = 2 * scale,
        onClick = ui.popout,
        onScroll = audio.scroll,
        help = if m.muted then "Muted" else (m.percent or "Volume"),
    }
    if m.muted or m.volume == 0 then
        props[1] = look.barGlyph(ctx, { name = "speaker.slash.fill", size = 13 * scale, color = "secondaryForeground" })
    elseif m.percent then
        props[1] = look.text{
            text = m.percent,
            size = 13 * scale,
            weight = "medium",
            color = "foreground",
        }
    end
    return look.bar(ctx, props)
end

function popout(ctx)
    local m = audio.model(ctx)
    return look.audioPanel and look.audioPanel(ctx, m)
        or look.panel(ctx, { w = look.width + 28, audio.content(ctx, nil, m) })
end
