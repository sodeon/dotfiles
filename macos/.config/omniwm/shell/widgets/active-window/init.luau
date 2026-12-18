-- SPDX-License-Identifier: GPL-2.0-only
-- Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

local look = require("../lib/look")

local function sanitizeShellKey(s: string): string
    return (string.gsub(s, "[^%w_]", "_"))
end

local function parseMonitorGeo(raw: string?): (number?, number?)
    if type(raw) ~= "string" then
        return nil
    end
    local fw, _, vw, _, nLeft = string.match(raw, "^(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+)$")
    local nfw, nvw, nnl = tonumber(fw), tonumber(vw), tonumber(nLeft)
    if nfw and nfw > 0 then
        return nvw or nfw, nnl or 0
    end
    return nil
end

local function dynamicMaxWidth(ctx, bar): number
    local vars = ctx.data.vars or {}
    local w, notchLeft = nil, nil
    if bar and bar.monitorId and bar.monitorId ~= "" then
        w, notchLeft = parseMonitorGeo(vars["mon_geo_" .. sanitizeShellKey(bar.monitorId)])
    end
    if not w and bar and bar.monitor and bar.monitor ~= "" then
        w, notchLeft = parseMonitorGeo(vars["mon_geo_name_" .. sanitizeShellKey(bar.monitor)])
    end
    if not w then
        w, notchLeft = parseMonitorGeo(vars["mon_geo_active"])
    end
    if not w then
        return 440
    end
    local scale = look.scale(ctx)
    local wsCount = if bar and bar.workspaces then #bar.workspaces else 3
    local wsEst = wsCount * 28 * scale + 20
    if notchLeft and notchLeft > 0 then
        return math.clamp(math.floor(notchLeft - wsEst - 32), 140, 800)
    end
    return math.clamp(math.floor(w * 0.45 - wsEst - 32), 200, 1000)
end

local function activeWindowPosition(bar): (number, number)
    if not bar or not bar.workspaces then
        return 0, 0
    end
    for _, ws in ipairs(bar.workspaces) do
        if ws.focused then
            local total = 0
            local current = 0
            for _, item in ipairs(ws.windows or {}) do
                if item.windows and #item.windows > 0 then
                    for _, w in ipairs(item.windows) do
                        total += 1
                        if w.focused and current == 0 then
                            current = total
                        end
                    end
                else
                    local n = math.max(1, item.count or 1)
                    if item.focused and current == 0 then
                        current = total + 1
                    end
                    total += n
                end
            end
            return current, total
        end
    end
    return 0, 0
end

local function model(ctx)
    local data = ctx.data
    if data.app == "" or data.app == "OmniWM" or data.bundle == "com.barut.OmniWM" then
        return nil
    end
    local settings = data.settings or {}
    local display = settings.display or "text_only"
    local showText = display ~= "icon_only" and not data.bar.style.vertical
    local rawTitle = if data.title ~= "" then data.title else data.app
    local title = string.gsub(rawTitle, "^[Yy]azi:%s*", "")
    if title == "" then
        title = rawTitle
    end
    local winIndex, winTotal = activeWindowPosition(data.bar)
    local configuredMax = tonumber(settings.maxWidth)
    local maxWidth = if configuredMax and configuredMax > 0 then configuredMax else dynamicMaxWidth(ctx, data.bar)
    return { app = data.app, bundle = data.bundle, display = display,
        title = title,
        winIndex = winIndex,
        winTotal = winTotal,
        help = if data.title ~= "" then data.app .. " — " .. data.title else data.app,
        showIcon = display ~= "text_only" or not showText, showText = showText,
        maxWidth = maxWidth }
end

function render(ctx)
    local m = model(ctx)
    if not m then
        return ui.box{ w = 0, h = 0 }
    end
    local behaviour = { onClick = "open-command-palette windows", help = m.help }
    local button = look.activeWindowBar and look.activeWindowBar(ctx, m)
    if not button then
        local scale = look.scale(ctx)
        local props = table.clone(behaviour)
        props.gap = 6 * scale
        if m.showIcon then
            props[#props + 1] = ui.icon{ app = m.bundle, w = 18 * scale, h = 18 * scale, placeholder = "app.dashed" }
        end
        if m.winTotal >= 2 then
            local idx = if m.winIndex > 0 then m.winIndex else 1
            props[#props + 1] = look.text{
                text = string.format("%d/%d", idx, m.winTotal),
                style = "mono",
                size = 14 * scale,
                weight = "medium",
                color = "secondaryForeground",
            }
        end
        if m.showText then
            props[#props + 1] = ui.row{ scroll = true, marquee = true, maxWidth = m.maxWidth,
                look.text{ text = m.title, size = 14 * scale, weight = "medium", color = "#A8C5DA" } }
        end
        button = look.bar(ctx, props)
    end
    for key, value in behaviour do
        button[key] = value
    end
    return button
end
