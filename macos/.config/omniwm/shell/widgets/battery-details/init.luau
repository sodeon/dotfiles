-- Minimal percentage-only battery widget for OmniWM Top Bar
local look = require("../lib/look")
local battery = require("../lib/battery")

function render(ctx)
    local state = battery.state(ctx)
    if not state then
        return ui.box{ w = 0, h = 0 }
    end
    local scale = look.scale(ctx)
    local label = if state.charging then state.percent .. "+" else state.percent
    local button = look.bar(ctx, {
        pad = 2 * scale,
        onClick = ui.popout,
        help = state.percent,
        look.text{
            text = label,
            size = 13 * scale,
            weight = "medium",
            color = state.tint,
        },
    })
    return button
end

function popout(ctx)
    return battery.popout(ctx)
end
