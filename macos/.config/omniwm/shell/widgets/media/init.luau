-- SPDX-License-Identifier: GPL-2.0-only
-- Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

local look = require("../lib/look")
local media = require("../lib/media")

function render(ctx)
    local m = media.state(ctx)
    if not m or not m.playing then
        return ui.box{ w = 0, h = 0 }
    end
    local behaviour = { onClick = ui.popout, onRightClick = m.toggle, help = m.help }
    local button = look.mediaBar and look.mediaBar(ctx, m)
    if not button then
        local scale = look.scale(ctx)
        local props = table.clone(behaviour)
        props[1] = look.barGlyph(ctx, { name = m.symbol, size = 15 * scale, color = "#A8C5DA" })
        if not ctx.data.bar.style.vertical then
            -- Compact track title (~45% of stock 160*scale) shown only while playing
            props[2] = look.text{ text = m.title, size = 14 * scale, weight = "medium", maxWidth = 72 * scale, color = "#A8C5DA" }
        end
        button = look.bar(ctx, props)
    end
    for key, value in behaviour do
        button[key] = value
    end
    return button
end

function popout(ctx)
    local m = media.model(ctx)
    return look.mediaPanel and look.mediaPanel(ctx, m)
        or look.panel(ctx, { w = look.width + 28, look.heading("Media"), media.content(ctx, false, nil, m) })
end
