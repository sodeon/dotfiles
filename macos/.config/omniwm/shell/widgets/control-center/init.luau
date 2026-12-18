-- SPDX-License-Identifier: GPL-2.0-only
-- Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM
-- 3-finger swipe DOWN dashboard (hidden 0px Top Bar anchor):
--   Left (screen left aligned) : Notifications
--   Middle (next to CC)        : System Stats (CPU/GPU/Memory/Disk/Network/Host)
--   Right (screen right)       : Control Center

local look = require("../lib/look")
local audio = require("../lib/audio")
local media = require("../lib/media")
local calendar = require("../lib/calendar")
local weather = require("../lib/weather")
local wifi = require("../lib/wifi")
local bluetooth = require("../lib/bluetooth")
local battery = require("../lib/battery")
local presentation = require("../lib/notification-style")
local relativeTime = require("../lib/notification-time")

-- Fine-tuned typography across all 3 dashboard panels
local SZ_HEAD = 15
local SZ_BODY = 14
local SZ_SUB = 13
local SZ_META = 12

-- Reference dimensions for >= 1160pt logical width (proportionally compact on narrower screens)
local BASE_CONTENT = 340
local BASE_SYS_W = 332
local BASE_NOTIF_W = 368
local BASE_PANEL_H = 524
local PANEL_PAD_TOTAL = 28 -- look.panel default pad = 14 on each side
local EDGE_MARGIN = 8
local PAIR_GAP = 10
local MIN_CENTER_GAP = 10
local TRACK = "foreground/0.08"
local GRAPH_H = 42
local PAGE = 8
local TEXT_PAGE = 8

type DashLayout = {
    content: number,
    inner: number,
    sysW: number,
    sysInner: number,
    notifW: number,
    panelH: number,
    dashW: number,
    compactH: boolean,
}

local function sanitizeShellKey(s: string): string
    return (string.gsub(s, "[^%w_]", "_"))
end

local function parseMonitorGeo(raw: string?): (number?, number?, number?, number?, number?)
    if type(raw) ~= "string" then
        return nil
    end
    local fw, fh, vw, vh, _, _, mbH = string.match(raw, "^(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+)$")
    local nfw, nfh, nvw, nvh, nmb = tonumber(fw), tonumber(fh), tonumber(vw), tonumber(vh), tonumber(mbH)
    if nfw and nfh and nvw and nvh and nfw > 0 and nfh > 0 then
        return nfw, nfh, nvw, nvh, nmb or 0
    end
    return nil
end

local function computeLayout(ctx: Context): DashLayout
    local data = ctx.data
    local vars = data.vars or {}
    local bar = data.bar
    local fw, fh, vw, vh, mbH = nil, nil, nil, nil, 0

    if bar and bar.monitorId and bar.monitorId ~= "" then
        fw, fh, vw, vh, mbH = parseMonitorGeo(vars["mon_geo_" .. sanitizeShellKey(bar.monitorId)])
    end
    if not fw and bar and bar.monitor and bar.monitor ~= "" then
        fw, fh, vw, vh, mbH = parseMonitorGeo(vars["mon_geo_name_" .. sanitizeShellKey(bar.monitor)])
    end
    if not fw then
        fw, fh, vw, vh, mbH = parseMonitorGeo(vars["mon_geo_active"])
    end
    if not fw and data.island and data.island.usableRect and data.island.usableRect.w > 0 then
        local u = data.island.usableRect
        fw, fh, vw, vh = u.w, u.h, u.w, u.h
        mbH = data.island.menuBar or 0
    end
    if not fw then
        fw, fh, vw, vh, mbH = 1280, 832, 1280, 804, 29
    end

    local dashW = math.max(640, math.floor((vw or fw) - EDGE_MARGIN * 2))
    local totalBaseOuter = (BASE_NOTIF_W + PANEL_PAD_TOTAL)
        + (BASE_SYS_W + PANEL_PAD_TOTAL)
        + (BASE_CONTENT + PANEL_PAD_TOTAL)
        + PAIR_GAP
        + MIN_CENTER_GAP

    local contentW = BASE_CONTENT
    local sysW = BASE_SYS_W
    local notifW = BASE_NOTIF_W
    if dashW < totalBaseOuter then
        local availInner = math.max(540, dashW - PANEL_PAD_TOTAL * 3 - PAIR_GAP - MIN_CENTER_GAP)
        local baseSum = BASE_CONTENT + BASE_SYS_W + BASE_NOTIF_W
        local ratio = availInner / baseSum
        contentW = math.max(200, math.floor(BASE_CONTENT * ratio))
        sysW = math.max(200, math.floor(BASE_SYS_W * ratio))
        notifW = math.max(200, availInner - contentW - sysW)
    end

    local barH = (bar and bar.style and bar.style.height) or (mbH and mbH > 0 and mbH) or 29
    local maxH = math.max(340, math.floor((fh or 832) - barH - 48))
    local panelH = math.min(BASE_PANEL_H, maxH)

    return {
        content = contentW,
        inner = contentW - 24,
        sysW = sysW,
        sysInner = sysW - 24,
        notifW = notifW,
        panelH = panelH,
        dashW = dashW,
        compactH = panelH < BASE_PANEL_H,
    }
end

local TABS = {
    { id = "overview", symbol = "square.grid.2x2", label = "Control Center" },
    { id = "audio", symbol = "speaker.wave.2.fill", label = "Audio" },
    { id = "displays", symbol = "display", label = "Displays" },
    { id = "media", symbol = "music.note", label = "Media" },
    { id = "calendar", symbol = "calendar", label = "Calendar" },
    { id = "weather", symbol = "cloud.sun.fill", label = "Weather" },
}

local function dashHeading(text: string, width: number?)
    return ui.row{ w = width, look.text{ text = text, size = SZ_HEAD, weight = "semibold" } }
end

--------------------------------------------------------------------------------
-- 1. Right Panel: Control Center
--------------------------------------------------------------------------------
local function card(L: DashLayout, props)
    props.w = L.content
    return look.group(props)
end

local function soundCard(ctx, L: DashLayout)
    local m = audio.state(ctx)
    if not m.volume then
        return card(L, { look.text{ text = "Unavailable", size = SZ_BODY, color = "secondaryForeground" } })
    end
    return card(L, {
        look.text{ text = "Sound", size = SZ_BODY, weight = "semibold" },
        ui.row{ w = L.inner, gap = 8,
            look.glyph{ name = m.symbol, w = 18, h = 18 },
            ui.slider{ value = m.level, w = math.max(60, L.inner - 118), h = 16,
                color = if m.muted then "mutedForeground" else "accent",
                onChange = m.set },
            look.text{ text = m.percent, size = SZ_SUB, w = 48, reserve = ctx.format.percent(1) },
            look.button(m.muteSymbol, m.mute) } })
end

local function brightnessSlider(ctx, display, L: DashLayout)
    local id = display.id or "main"
    local drag = ctx.state.brightnessDrag
    local level = if drag and drag.id == id then drag.level else display.value / 100
    local command = if display.id then "brightness display " .. display.id else "brightness"
    return ui.row{ w = L.inner, gap = 8,
        look.glyph{ name = "sun.max", w = 18, h = 18 },
        ui.slider{ key = "display-brightness-" .. id, value = level, w = math.max(60, L.inner - 82), h = 16,
            color = "accent", help = display.name, onChange = function(owner, event)
                local value = event.value and math.clamp(event.value, 0, 1)
                if event.phase == "ended" or event.phase == "cancelled" then
                    owner.state.brightnessDrag = nil
                    if event.phase == "ended" and value then
                        omniwm.run(string.format("%s set %d", command, math.round(value * 100)))
                    end
                elseif value then
                    owner.state.brightnessDrag = { id = id, level = value }
                end
            end },
        look.text{ text = ctx.format.percent(level), size = SZ_SUB, w = 48, reserve = ctx.format.percent(1) } }
end

local function brightnessCard(ctx, unavailable: string, L: DashLayout)
    local brightness = ctx.data.brightness
    local displays = brightness and brightness.displays or {}
    if brightness and brightness.available and not brightness.mainDisplayId then
        displays = table.clone(displays)
        table.insert(displays, 1, { name = "Main Display", value = brightness.value, available = true })
    end
    local rows = { w = L.inner, gap = 8, center = false }
    for _, display in displays do
        local control = if display.available then brightnessSlider(ctx, display, L) else
            look.text{ text = unavailable, size = SZ_BODY, color = "secondaryForeground" }
        rows[#rows + 1] = ui.column{ w = L.inner, gap = 4, center = false,
            look.text{ text = display.name, size = SZ_BODY, maxWidth = L.inner }, control }
    end
    if #displays == 0 then
        rows[#rows + 1] = look.text{ text = unavailable, size = SZ_BODY, color = "secondaryForeground" }
    elseif #displays > 5 then
        rows.h = 240
        rows.scroll = true
    end
    return card(L, { dashHeading("Brightness"), ui.column(rows) })
end

local function displaysTab(ctx, L: DashLayout)
    local unavailable = "Unavailable"
    local nightShift = ctx.data.nightShift
    local available = nightShift and nightShift.available
    local enabled = available and nightShift.enabled
    local nightShiftStatus = if not available then unavailable elseif enabled then "On" else "Off"
    return ui.column{ w = L.content, gap = 8, center = false,
        brightnessCard(ctx, unavailable, L),
        card(L, { hover = if available then look.hover else nil,
            onClick = if not available then nil elseif enabled then "night-shift off" else "night-shift on",
            ui.row{ w = L.inner, gap = 8,
                look.glyph{ name = "sun.horizon", w = 22, h = 16,
                    color = if enabled then "accent" else "secondaryForeground" },
                look.text{ text = "Night Shift", size = SZ_BODY, grow = 1 },
                look.text{ text = nightShiftStatus, size = SZ_BODY, color = "secondaryForeground" } } }),
        card(L, { hover = look.hover, onClick = "brightness settings",
            ui.row{ w = L.inner, gap = 8,
                look.glyph{ name = "display", w = 22, h = 16 },
                look.text{ text = "Displays Settings…", size = SZ_BODY, grow = 1 },
                look.glyph{ name = "chevron.right", w = 11, h = 11, color = "secondaryForeground" } } }) }
end

local function connection(L: DashLayout, name: string, text: string, glyph, command: string)
    local width = (L.content - 12) / 2
    return look.group{ w = width, gap = 6, hover = look.hover, onClick = command,
        ui.row{ gap = 6,
            glyph,
            look.text{ text = name, size = SZ_BODY, weight = "semibold" } },
        look.text{ text = text, size = SZ_META, color = "secondaryForeground", maxWidth = width - 24 } }
end

local function overview(ctx, L: DashLayout)
    local network = wifi.model(ctx)
    local radio = bluetooth.state(ctx)
    local wired = network ~= nil and network.wired
    local wireless = if not network then "Unavailable"
        elseif wired then "Connected"
        else network.power and network.ssid or network.connectionStatus
    local devices = if not radio then "Unavailable"
        elseif not radio.granted then "Allow Access"
        elseif not radio.power then "Off"
        elseif radio.connected > 0 then tostring(radio.connected) .. " · " .. "Connected"
        else "On"
    local rows = { w = L.content, gap = 10, center = false,
        ui.row{ gap = 12,
            connection(L, if wired then "Ethernet" else "Wi-Fi", wireless,
                look.glyph{ name = if wired then "network" elseif network and network.power then "wifi" else "wifi.slash",
                    w = 17, h = 17,
                    color = if wired or network and network.connected then "accent" else "secondaryForeground" },
                wifi.settings),
            connection(L, "Bluetooth", devices,
                bluetooth.rune(17, if radio and radio.power then "accent" else "secondaryForeground"),
                if radio and not radio.granted then "bluetooth authorize" else "bluetooth settings") },
        soundCard(ctx, L),
        media.content(ctx, true, L.content) }
    local dark = ctx.data.appearance == "dark"
    rows[#rows + 1] = ui.row{ w = L.content, gap = 6,
        look.group{ w = L.content - 42, hover = look.hover, onClick = "appearance toggle",
            ui.row{ w = L.inner - 42, gap = 8,
                look.glyph{ name = if dark then "moon.fill" else "sun.max.fill", w = 22, h = 17,
                    color = if dark then "accent" else "secondaryForeground" },
                look.text{ text = "Dark Mode", size = SZ_BODY, grow = 1 },
                look.text{ text = if dark then "On" else "Off", size = SZ_BODY,
                    color = "secondaryForeground" } } },
        look.button("chevron.right", "appearance settings",
            { w = 36, h = 38, help = "Appearance Settings…" }) }
    local charge = battery.model(ctx)
    if charge then
        rows[#rows + 1] = card(L, { hover = look.hover, onClick = charge.settings,
            ui.row{ w = L.inner, gap = 8,
                look.glyph{ name = charge.symbol, w = 22, h = 17 },
                look.text{ text = "Battery", size = SZ_BODY, grow = 1 },
                look.text{ text = charge.percent, size = SZ_BODY },
                look.glyph{ name = "chevron.right", w = 11, h = 11, color = "secondaryForeground" } },
            look.text{ text = charge.status, size = SZ_META, color = "secondaryForeground" } })
    end
    return ui.column(rows)
end

local SECTIONS = {
    overview = overview,
    audio = function(ctx, L: DashLayout) return audio.content(ctx, L.content) end,
    displays = displaysTab,
    media = function(ctx, L: DashLayout) return media.content(ctx, false, L.content) end,
    calendar = function(ctx, L: DashLayout) return calendar.content(ctx, L.content) end,
    weather = function(ctx, L: DashLayout) return weather.content(ctx, true, L.content) end,
}

local function selected(ctx): string
    local tab = ctx.state.tab or (ctx.data.settings or {}).tab
    return if SECTIONS[tab] then tab else "overview"
end

local function controlCenterPanel(ctx, L: DashLayout)
    local current = selected(ctx)
    local tabs = { w = L.content, gap = 4 }
    local tabWidth = (L.content - tabs.gap * (#TABS - 1)) / #TABS
    local title = "Control Center"
    for _, tab in TABS do
        local active = tab.id == current
        if active then
            title = tab.label
        end
        tabs[#tabs + 1] = look.button(tab.symbol, function(state)
            state.state.tab = tab.id
        end, { w = tabWidth, h = 32, help = tab.label, fill = if active then "foreground/0.10" else nil })
    end
    local props = {
        w = L.content + PANEL_PAD_TOTAL,
        dashHeading(title),
        ui.row(tabs),
        SECTIONS[current](ctx, L),
    }
    if L.compactH then
        props.h = L.panelH
        props.scroll = true
    end
    return look.panel(ctx, props)
end

--------------------------------------------------------------------------------
-- 2. Middle Panel (next to Control Center): System Stats
--------------------------------------------------------------------------------
local function rounded(bytes: number): number
    if bytes <= 0 then return 0 end
    local scale = 10 ^ (math.floor(math.log10(bytes)) - 2)
    return math.round(bytes / scale) * scale
end

local function fraction(used: number, total: number): number?
    return if total > 0 then math.clamp(used / total, 0, 1) else nil
end

local function formatUptime(seconds: number): string
    local total = math.floor(seconds)
    local days = total // 86400
    local hours = (total % 86400) // 3600
    local minutes = (total % 3600) // 60
    if days > 0 then return string.format("%dd %dh %dm", days, hours, minutes) end
    if hours > 0 then return string.format("%dh %dm", hours, minutes) end
    return string.format("%dm", minutes)
end

local function pressureName(pressure: string): string
    if pressure == "normal" then return "Normal" end
    return if pressure == "warning" then "Warning" else "Critical"
end

local function formatSpeed(ctx, bytes: number?): string
    return ctx.format.bytes(bytes or 0, "file") .. "/s"
end

local function sparklinePath(values: { number }, width: number, height: number, top: number): string?
    if #values < 2 then return nil end
    local parts = table.create(#values)
    for index, value in values do
        local x = (index - 1) * width / (#values - 1)
        local y = height - math.clamp(value / top, 0, 1) * height
        parts[index] = string.format("%s %.2f %.2f", index == 1 and "M" or "L", x, y)
    end
    return table.concat(parts, " ")
end

local function sysLine(symbol: string, label: string, value: string, inner: number)
    return ui.row{ w = inner, gap = 8,
        look.glyph{ name = symbol, w = 15, h = 15, color = "secondaryForeground" },
        look.text{ text = label, size = SZ_SUB, grow = 1 },
        look.text{ text = value, size = SZ_SUB, weight = "medium" } }
end

local function sysMeter(metric, inner: number)
    local title = { w = inner, gap = 8,
        look.glyph{ name = metric.symbol, w = 16, h = 16, color = "secondaryForeground" },
        look.text{ text = metric.title, size = SZ_BODY, grow = 1 } }
    if metric.temperatureText then
        title[#title + 1] = look.text{ text = metric.temperatureText, size = SZ_META,
            color = metric.hot and "error" or "secondaryForeground" }
    end
    title[#title + 1] = look.text{ text = metric.percent, size = SZ_BODY, weight = "medium" }
    return ui.column{ w = inner, gap = 5, center = false,
        ui.row(title),
        ui.progress{ value = metric.value or 0, w = inner, h = 4.5, radius = 2, fill = TRACK,
            color = if metric.warn or metric.hot then "warning" else "accent" },
        look.text{ text = metric.detail, size = SZ_META, color = "secondaryForeground", maxWidth = inner, lines = 1 } }
end

local function parseSysPerf(raw: string?)
    if type(raw) ~= "string" or raw == "" then
        return nil
    end
    local vals: { number } = {}
    for tok in string.gmatch(raw, "[^,]+") do
        local n = tonumber(tok)
        if not n then
            return nil
        end
        vals[#vals + 1] = n
    end
    if #vals < 10 then
        return nil
    end
    return {
        cpuPct = vals[1],
        eMHz = vals[2],
        pMHz = vals[3],
        eActPct = vals[4],
        pActPct = vals[5],
        gpuPct = vals[6],
        gpuMHz = vals[7],
        gpuActPct = vals[8],
        gpuW = vals[9],
        cpuW = vals[10],
    }
end

local function formatClock(mhz: number, actPct: number): string
    if mhz <= 0 or actPct < 0.3 then
        return "idle"
    end
    if mhz >= 1000 then
        return string.format("%.2f GHz", mhz / 1000)
    end
    return string.format("%.0f MHz", mhz)
end

local function formatWatts(w: number): string
    if w >= 1.0 then
        return string.format("%.1fW", w)
    end
    return string.format("%.2fW", w)
end

local function systemPanel(ctx, L: DashLayout)
    local data = ctx.data
    local system = data.system
    local thermal = data.thermal
    local sensors = data.sensors
    local perf = parseSysPerf(data.vars and data.vars.sys_perf)
    local cpu = data.cpu and data.cpu / 100
    local gpu = data.gpu and data.gpu / 100
    local loading = "Loading…"

    local cpuVal = cpu
    local cpuDetail = cpu and "Total processor" or "Waiting for delta"
    if perf then
        cpuVal = math.clamp(perf.cpuPct / 100, 0, 1)
        cpuDetail = string.format("E %s · P %s", formatClock(perf.eMHz, perf.eActPct), formatClock(perf.pMHz, perf.pActPct))
        if perf.cpuW >= 0.05 then
            cpuDetail ..= " · " .. formatWatts(perf.cpuW)
        elseif sensors and sensors.system and sensors.system >= 0.1 then
            cpuDetail ..= " · Sys " .. formatWatts(sensors.system)
        end
    end

    local gpuVal = gpu
    local gpuName = thermal and thermal.gpuName or nil
    local gpuDetail = gpuName or (gpu and "Device utilization" or "Unavailable")
    if perf then
        gpuVal = math.clamp(perf.gpuPct / 100, 0, 1)
        local gClock = formatClock(perf.gpuMHz, perf.gpuActPct)
        local parts: { string } = {}
        if gpuName and gpuName ~= "" then
            parts[#parts + 1] = gpuName
        end
        parts[#parts + 1] = gClock
        if perf.gpuW >= 0.01 then
            parts[#parts + 1] = formatWatts(perf.gpuW)
        end
        gpuDetail = table.concat(parts, " · ")
    end

    local mCpu = { title = "CPU", symbol = "cpu", value = cpuVal,
        detail = cpuDetail,
        temperature = thermal and thermal.cpu }
    local mGpu = { title = "GPU", symbol = "cube", value = gpuVal,
        detail = gpuDetail,
        temperature = thermal and thermal.gpu }
    local mMem = { title = "Memory", symbol = "memorychip",
        value = data.memory and data.memory / 100, detail = loading }
    local mDisk = { title = "Disk", symbol = "internaldrive",
        value = data.disk and data.disk / 100, detail = loading }

    local hostRow
    if system then
        local memory = system.memory
        mMem.value = fraction(memory.used, memory.total)
        mMem.detail = ctx.format.bytes(memory.used) .. " / " .. ctx.format.bytes(memory.total)
        if memory.pressure then
            mMem.detail ..= " · " .. pressureName(memory.pressure)
        end
        local disk = system.disk
        mDisk.value = fraction(disk.used, disk.total)
        mDisk.detail = ctx.format.bytes(disk.used, "file") .. " / " .. ctx.format.bytes(disk.total, "file")
            .. " · " .. ctx.format.bytes(rounded(math.max(disk.total - disk.used, 0)), "file") .. " free"
        hostRow = ui.row{ w = L.sysW, gap = 8,
            look.glyph{ name = "desktopcomputer", w = 22, h = 22 },
            ui.column{ gap = 2, center = false, grow = 1,
                look.text{ text = system.host.name, size = SZ_BODY, weight = "semibold", maxWidth = math.max(80, L.sysW - 112) },
                look.text{ text = system.host.chip, size = SZ_META, color = "secondaryForeground", maxWidth = math.max(80, L.sysW - 112) } },
            look.text{ text = formatUptime(system.uptime), size = SZ_META, color = "secondaryForeground" } }
    else
        hostRow = dashHeading("System", L.sysW)
    end

    local metricsList = { mCpu, mGpu, mMem, mDisk }
    local metricsGroup = { w = L.sysW, gap = 12 }
    for _, metric in metricsList do
        metric.percent = metric.value and ctx.format.percent(metric.value) or "—"
        metric.warn = metric.value ~= nil and metric.value >= 0.9
        metric.hot = metric.temperature ~= nil and metric.temperature > 90
        metric.temperatureText = metric.temperature
            and string.format("%s°C", ctx.format.number(metric.temperature, 0)) or nil
        metricsGroup[#metricsGroup + 1] = sysMeter(metric, L.sysInner)
    end

    local history = data.networkHistory
    local netDown = formatSpeed(ctx, data.network and data.network.down)
    local netUp = formatSpeed(ctx, data.network and data.network.up)
    local netTotal = history and string.format("↓%s ↑%s",
        ctx.format.bytes(history.received, "file"),
        ctx.format.bytes(history.sent, "file")) or "…"

    local graph = { w = L.sysInner, h = GRAPH_H, radius = 6, fill = TRACK }
    if history and #history.down >= 2 then
        local top = 1024
        for _, v in history.down do top = math.max(top, v) end
        for _, v in history.up do top = math.max(top, v) end
        local dPath = sparklinePath(history.down, L.sysInner, GRAPH_H, top)
        local uPath = sparklinePath(history.up, L.sysInner, GRAPH_H, top)
        if uPath then
            graph[#graph + 1] = ui.path{ w = L.sysInner, h = GRAPH_H, viewBox = { 0, 0, L.sysInner, GRAPH_H },
                d = uPath, border = "secondaryForeground", borderWidth = 1.2 }
        end
        if dPath then
            graph[#graph + 1] = ui.path{ w = L.sysInner, h = GRAPH_H, viewBox = { 0, 0, L.sysInner, GRAPH_H },
                d = dPath, border = "accent", borderWidth = 1.5 }
        end
    else
        graph[#graph + 1] = look.text{ text = "Collecting data…", size = SZ_META, color = "secondaryForeground" }
    end

    local netCard = look.group{ w = L.sysW, gap = 7,
        ui.row{ w = L.sysInner, gap = 8,
            look.glyph{ name = "network", w = 16, h = 16, color = "secondaryForeground" },
            look.text{ text = "Network", size = SZ_BODY, weight = "semibold", grow = 1 } },
        ui.stack(graph),
        sysLine("arrow.down", "Download", netDown, L.sysInner),
        sysLine("arrow.up", "Upload", netUp, L.sysInner),
        sysLine("arrow.up.arrow.down", "Total", netTotal, L.sysInner) }

    return look.panel(ctx, {
        w = L.sysW + PANEL_PAD_TOTAL,
        h = L.panelH,
        scroll = true,
        hostRow,
        look.group(metricsGroup),
        netCard,
    })
end

--------------------------------------------------------------------------------
-- 3. Left Panel (screen left aligned): Notifications
--------------------------------------------------------------------------------
local function consume() end

local function nTextNode(props)
    local p = table.clone(props)
    if p.style == "bold" then
        p.style = nil
        p.size = SZ_BODY
        p.weight = "semibold"
    elseif p.style == "small" then
        p.style = nil
        p.size = SZ_META
    else
        p.style = nil
        p.size = p.size or SZ_SUB
    end
    return look.text(p)
end

local function nButton(title, action)
    local enabled = action ~= nil
    return ui.box{
        pad = 5,
        radius = 7,
        hover = if enabled then look.hover else nil,
        opacity = if enabled then 1 else 0.4,
        onClick = action or consume,
        look.text{ text = title, size = SZ_META },
    }
end

local function visibleItems(value, ctx)
    if not value then return {} end
    local dispatched = {}
    for _, id in value.dispatched or {} do
        dispatched[string.lower(id)] = true
    end
    local now = ctx and ctx.data and ctx.data.seconds or 0
    local cleared = ctx and ctx.state and ctx.state.clearedIds or nil
    if cleared then
        for id, untilTs in pairs(cleared) do
            if untilTs > now then
                dispatched[id] = true
            else
                cleared[id] = nil
            end
        end
    end
    if next(dispatched) == nil then
        return value.items or {}
    end
    local items = {}
    for _, item in value.items or {} do
        if not dispatched[string.lower(item.id)] then
            items[#items + 1] = item
        end
    end
    return items
end

local function canDismiss(value)
    return value and value.membershipComplete
        and (value.state == "ready" or value.state == "empty" or value.state == "incomplete")
end

local function allSourcesSupported(value)
    for _, item in visibleItems(value) do
        if not item.actionsSupported then return false end
    end
    return true
end

local function sourceStatus(value)
    if not allSourcesSupported(value) then
        if not value.metadataComplete then
            return "Some notification details could not be read."
        end
        return "Some notification sources cannot be cleared."
    end
    return nil
end

local function replyAction(item)
    local reply = nil
    for _, action in item.actions or {} do
        if type(action) == "table" and type(action.title) == "string" and action.title ~= ""
            and type(action.textInputButtonTitle) == "string" and action.textInputButtonTitle ~= "" then
            if reply then return nil end
            reply = action
        end
    end
    if reply then
        local count = 0
        for _, action in item.actions or {} do
            if type(action) == "table" and action.title == reply.title then count += 1 end
        end
        if count ~= 1 then return nil end
    end
    return reply
end

local function actionMessage(action)
    if not action then return nil end
    if action.state == "pending" then
        return if action.kind == "reply" then "Submitting reply…" else "Dismissing notification…"
    elseif action.state == "dispatched" then
        return if action.kind == "reply" then "Reply submitted." else "Dismiss requested."
    elseif action.state == "dispatchedPanelOpen" then
        return "Action submitted. Close Notification Center to continue."
    elseif action.state == "failedPanelOpen" then
        return "Action failed. Close Notification Center and try again."
    elseif action.state == "notFound" then
        return "This notification is no longer available."
    elseif action.state == "historyClosed" then
        return "Notification Center closed."
    elseif action.state == "denied" then
        return "Accessibility access is required for notification actions."
    elseif action.state == "unavailable" then
        return "Notification Center is unavailable."
    elseif action.state == "ambiguous" then
        return "The native notification action could not be matched."
    elseif action.state == "unsupported" then
        return "This notification action is unavailable."
    elseif action.state == "failed" then
        return "The notification action failed."
    elseif action.state == "cancelled" then
        return "Notification action cancelled."
    elseif action.state == "timeout" then
        return "Notification Center did not complete the action."
    end
    return nil
end

local function emptyReply(value)
    for _, scalar in utf8.codes(value) do
        if not ((scalar >= 9 and scalar <= 13) or scalar == 32 or scalar == 133 or scalar == 160
            or scalar == 5760 or (scalar >= 8192 and scalar <= 8203) or scalar == 8232 or scalar == 8233
            or scalar == 8239 or scalar == 8287 or scalar == 12288) then
            return false
        end
    end
    return true
end

local function syncReplies(ctx, value)
    ctx.state.drafts = ctx.state.drafts or {}
    local action = if value then value.action else nil
    local key = if action then action.bundle .. ":" .. action.id .. ":" .. action.kind .. ":" .. action.state else nil
    if key ~= ctx.state.lastAction then
        ctx.state.lastAction = key
        local matching = false
        for _, item in (if value then value.items or {} else {}) do
            if string.lower(item.id) == (if action then action.id else nil) and item.bundle == action.bundle then
                matching = true
                break
            end
        end
        if action and matching and (action.state == "dispatched" or action.state == "dispatchedPanelOpen") and action.kind == "reply" then
            ctx.state.drafts[action.id] = nil
            if ctx.state.reply == action.id then
                ctx.state.reply = nil
                ctx.state.replyError = nil
            end
        end
    end
    if canDismiss(value) then
        local retained = {}
        for _, item in value.items or {} do retained[string.lower(item.id)] = true end
        for id in ctx.state.drafts do
            if not retained[id] then ctx.state.drafts[id] = nil end
        end
        if ctx.state.reply and not retained[ctx.state.reply] then
            ctx.state.reply = nil
            ctx.state.replyError = nil
        end
    end
end

local function nText(rows, value, width, style, color, ctx, key)
    if type(value) ~= "string" or value == "" then return end
    if not utf8.len(value) then
        rows[#rows + 1] = nTextNode{ text = string.format("Data (%d bytes)", #value), style = "small", color = "secondaryForeground" }
        return
    end
    local starts = { 1 }
    local first = 1
    while first <= #value do
        local following = utf8.offset(value, 1025, first) or (#value + 1)
        local scan = first
        for line = 1, 128 do
            local newline = string.find(value, "\n", scan, true)
            if not newline or newline >= following then break end
            scan = newline + 1
            if line == 128 then following = scan end
        end
        starts[#starts + 1] = following
        first = following
    end
    local pages = math.max(1, math.ceil((#starts - 1) / TEXT_PAGE))
    local page = math.clamp(if ctx then (ctx.state.textPages or {})[key] or 1 else 1, 1, pages)
    for index = (page - 1) * TEXT_PAGE + 1, math.min(page * TEXT_PAGE, #starts - 1) do
        rows[#rows + 1] = nTextNode{ text = string.sub(value, starts[index], starts[index + 1] - 1),
            maxWidth = width, lines = 255, style = style, color = color }
    end
    if pages > 1 and ctx then
        local function select(state, selectedPage)
            state.state.textPages = state.state.textPages or {}
            state.state.textPages[key] = selectedPage
        end
        rows[#rows + 1] = ui.row{ gap = 5,
            nButton("Prev", function(state) select(state, math.max(1, page - 1)) end),
            nTextNode{ text = tostring(page) .. " / " .. tostring(pages), style = "small", color = "secondaryForeground" },
            nButton("Next", function(state) select(state, math.min(pages, page + 1)) end) }
    end
end

local function nLabel(value)
    if type(value) == "string" then return value end
    if type(value) == "table" then
        for _, shown in { value.displayName, value.name, value.handle } do
            if type(shown) == "string" and shown ~= "" then return shown end
        end
    end
    return nil
end

local function composer(ctx, item, action, width, busy)
    local id = string.lower(item.id)
    local draft = ctx.state.drafts[id] or ""
    local function send(next)
        local value = next.state.drafts[id] or ""
        if value == "" or emptyReply(value) then
            next.state.replyError = "Enter a reply before sending."
            return
        end
        if #value > 4096 then
            next.state.replyError = "Reply exceeds the 4096-byte limit."
            return
        end
        local encoded = table.create(#value)
        for index = 1, #value do encoded[index] = string.format("%02x", string.byte(value, index)) end
        next.state.replyError = nil
        omniwm.run("notifications reply " .. item.bundle .. " " .. id .. " " .. table.concat(encoded))
    end
    local function cancel(next)
        next.state.reply = nil
        next.state.replyError = nil
    end
    local rows = { w = width, pad = 6, gap = 6, center = false, onClick = consume,
        ui.input{ key = "notification-reply-" .. id, w = width - 12, h = 68, multiline = true, maxLength = 1024,
            text = draft, placeholder = if type(action.textInputPlaceholder) == "string" then action.textInputPlaceholder else nil,
            focus = true, color = "foreground",
            onChange = function(next, event)
                if event.text == nil then return end
                next.state.drafts[id] = event.text
                next.state.replyError = nil
            end,
            onCommit = send, onCancel = cancel },
        ui.row{ gap = 6,
            nButton("Send", if busy or draft == "" then nil else send),
            nButton("Cancel", cancel) } }
    if ctx.state.replyError then
        rows[#rows + 1] = nTextNode{ text = ctx.state.replyError, style = "small", color = "secondaryForeground",
            maxWidth = width - 12, lines = 4 }
    end
    return presentation.group(rows, true)
end

local function notificationCard(ctx, item, L: DashLayout)
    local width = L.notifW - 8
    local content = width - 16
    local id = string.lower(item.id)
    local value = ctx.data.notifications
    local action = value.action
    local busy = (action and action.state == "pending") or (value.dismissAll and value.dismissAll.active)
    local rows = { key = item.id, w = width, gap = 6, pad = 9, center = false,
        onClick = if item.actionsSupported then "notifications open " .. item.bundle else nil }
    local app = nil
    for _, candidate in value.apps or {} do
        if candidate.bundle == item.bundle then
            app = candidate
            break
        end
    end
    local name = if app then app.name or item.bundle else item.bundle
    rows[#rows + 1] = ui.row{ w = content, gap = 6,
        ui.icon{ app = item.bundle, w = 18, h = 18, placeholder = "app" },
        nTextNode{ text = name, style = "small", grow = 1, maxWidth = math.max(80, content - 140) },
        nTextNode{ text = relativeTime(ctx, item.date), style = "small", color = "secondaryForeground" },
        nButton("×", if canDismiss(value) and item.actionsSupported and not busy
            then "notifications dismiss " .. item.bundle .. " " .. id else nil) }
    local seen = {}
    for _, shown in { item.title, item.subtitle } do
        if type(shown) == "string" then seen[shown] = true end
    end
    local communication = item.communication
    if type(communication) == "table" then
        for index, shown in { nLabel(communication.sender), nLabel(communication.conversation) or communication.displayName } do
            if type(shown) == "string" and shown ~= "" and not seen[shown] then
                seen[shown] = true
                nText(rows, shown, content, "small", "secondaryForeground", ctx, item.id .. ":communication:" .. index)
            end
        end
    end
    nText(rows, item.title, content, "bold", nil, ctx, item.id .. ":title")
    nText(rows, item.subtitle, content, "body", "secondaryForeground", ctx, item.id .. ":subtitle")
    local body = item.body
    if type(body) == "string" and body ~= "" then
        local expanded = (ctx.state.expanded or {})[id] == true
        local length = utf8.len(body) or #body
        local newlines = select(2, string.gsub(body, "\n", "\n"))
        local collapsible = length > 160 or newlines >= 3
        if expanded or not collapsible then
            nText(rows, body, content, "body", nil, ctx, item.id .. ":body")
        elseif utf8.len(body) then
            local last = utf8.offset(body, 161) or (#body + 1)
            rows[#rows + 1] = nTextNode{ text = string.sub(body, 1, last - 1), maxWidth = content, lines = 3 }
        else
            nText(rows, body, content, "body", nil)
        end
        if collapsible then
            rows[#rows + 1] = nButton(if expanded then "Show Less" else "Show More", function(next)
                next.state.expanded = next.state.expanded or {}
                next.state.expanded[id] = not expanded
            end)
        end
    end
    local attachmentIndicator = false
    for _, attachment in item.attachments or {} do
        local image = attachment.image
        if type(image) == "userdata" and image.kind == "image" and image.state == "ready" then
            rows[#rows + 1] = ui.image{ image = image, w = content, h = 128, radius = 6 }
        elseif attachment.available == true then
            attachmentIndicator = true
        end
    end
    if attachmentIndicator then
        nText(rows, "Attachment", content, "small", "secondaryForeground")
    end
    local reply = if value.complete == true and item.actionsSupported then replyAction(item) else nil
    if reply then
        rows[#rows + 1] = nButton("Reply", if busy then nil else function(next)
            next.state.reply = if next.state.reply == id then nil else id
            next.state.replyError = nil
        end)
        if ctx.state.reply == id then
            rows[#rows + 1] = composer(ctx, item, reply, content, busy)
        end
    end
    if action and action.id == id and action.bundle == item.bundle then
        nText(rows, actionMessage(action), content, "small", "secondaryForeground")
    end
    return presentation.group(rows)
end

local function batchMessage(batch)
    if not batch then return nil end
    if batch.state == "pending" then
        return string.format("Clearing: %d of %d", batch.completed, batch.total)
    elseif batch.state == "cancelling" then
        return "Stopping…"
    elseif batch.state == "cancelled" then
        return string.format("Cancelled (%d/%d cleared).", batch.completed, batch.total)
    elseif batch.state == "partial" then
        return string.format("Cleared with %d failed.", batch.failed)
    elseif batch.state == "completed" then
        return string.format("Dismissal requested: %d", batch.completed)
    elseif batch.state == "failed" then
        return "Clear All could not finish."
    end
    return nil
end

local function notifStatus(value)
    if not value then return "Loading notifications…" end
    if value.state == "accessDenied" then
        return "需要開啟 Full Disk Access 給 OmniWM 才能讀取通知（系統設定 → 隱私權與安全性 → 完整磁碟取用權）。"
    elseif value.state == "unavailable" then
        return "The notification database is unavailable."
    elseif value.state == "queryError" then
        return "The notification database could not be read."
    elseif value.state == "malformed" then
        return "The notification database contains unsupported data."
    elseif value.state == "incomplete" or value.complete == false or not value.membershipComplete then
        if value.membershipComplete then
            return sourceStatus(value) or "Some notification details could not be read."
        end
        return "Notification list is incomplete."
    elseif value.state ~= "ready" and value.state ~= "empty" then
        return "Loading notifications…"
    end
    return sourceStatus(value)
end

local function notificationsPanel(ctx, L: DashLayout)
    local value = ctx.data.notifications
    syncReplies(ctx, value)
    local items = visibleItems(value, ctx)
    local busy = value and ((value.action and value.action.state == "pending") or (value.dismissAll and value.dismissAll.active))
    local pages = math.max(1, math.ceil(#items / PAGE))
    local page = math.clamp(ctx.state.page or 1, 1, pages)
    local headerTitle = if #items > 0 then string.format("Notifications (%d)", #items) else "Notifications"
    local header = ui.row{ w = L.notifW, gap = 4,
        dashHeading(headerTitle),
        ui.box{ grow = 1 },
        nButton("Clear All",
            if #items > 0 then function()
                local now = ctx.data.seconds or 0
                local cleared = ctx.state.clearedIds or {}
                for _, item in ipairs(items) do
                    cleared[string.lower(item.id)] = now + 12
                end
                ctx.state.clearedIds = cleared
                omniwm.invokeFlexCommand("clear-all-notifications")
            end else nil),
        nButton("Native", function() omniwm.invokeFlexCommand("open-native-notifications") end),
        nButton("Settings", "notifications settings") }

    local listRows = { w = L.notifW, h = math.max(180, L.panelH - 68), gap = 8, center = false, scroll = true }
    local issue = notifStatus(value)
    if issue then
        nText(listRows, issue, L.notifW - 8, "body", "secondaryForeground")
    end
    if #items == 0 and canDismiss(value) then
        listRows[#listRows + 1] = nTextNode{ text = "No notifications", color = "secondaryForeground" }
    end
    if value and value.error and value.error ~= "" and value.error ~= "Notification snapshot incomplete" then
        nText(listRows, value.error, L.notifW - 8, "small", "secondaryForeground")
    end
    if value and value.dismissAll then
        local batch = value.dismissAll
        local progress = { w = L.notifW - 8, gap = 6 }
        nText(progress, batchMessage(batch), math.max(100, L.notifW - 100), "small", "secondaryForeground")
        if batch.active then
            progress[#progress + 1] = nButton("Cancel",
                if batch.state ~= "cancelling" then "notifications cancel-dismiss-all" else nil)
        end
        listRows[#listRows + 1] = ui.row(progress)
    end
    for index = (page - 1) * PAGE + 1, math.min(page * PAGE, #items) do
        listRows[#listRows + 1] = notificationCard(ctx, items[index], L)
    end
    if pages > 1 then
        listRows[#listRows + 1] = ui.row{ w = L.notifW - 8, gap = 8, center = true,
            nButton("Previous", function(state) state.state.page = math.max(1, page - 1) end),
            nTextNode{ text = tostring(page) .. " / " .. tostring(pages), style = "small", color = "secondaryForeground" },
            nButton("Next", function(state) state.state.page = math.min(pages, page + 1) end) }
    end
    return look.panel(ctx, {
        w = L.notifW + PANEL_PAD_TOTAL,
        h = L.panelH,
        header,
        ui.column(listRows),
    })
end

--------------------------------------------------------------------------------
-- Hidden 0px Top Bar Anchor & Full-Width 3-Panel Dashboard Popout
--------------------------------------------------------------------------------
function render(_ctx: Context)
    -- Invisible 0x0 anchor on Top Bar so icons are hidden while 3-finger swipe DOWN toggles popout
    return ui.box{ w = 0, h = 0 }
end

function popout(ctx: Context)
    local L = computeLayout(ctx)
    local leftNotif = notificationsPanel(ctx, L)
    local rightPair = ui.row{ gap = PAIR_GAP, center = false,
        systemPanel(ctx, L),
        controlCenterPanel(ctx, L),
    }
    -- Transparent full-width container:
    -- Notifications aligned to screen left, System + Control Center paired at screen right
    return ui.row{
        w = L.dashW,
        center = false,
        leftNotif,
        ui.box{ grow = 1 },
        rightPair,
    }
end
