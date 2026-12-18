-- Minimal pitch-black Notch-aware Top Bar layout for MacBook Air
-- Left of Notch: compact workspaces (no app icons) + wide active-window title + scratchpads
-- Right of Notch: media (when playing), wifi, volume, battery, clock
-- (control-center stays registered as a 0px hidden anchor so 3-finger swipe DOWN toggles the 3-panel dashboard)

return {
    theme = "native",
    leading = { "workspaces", "active-window", "scratchpads" },
    center = {},
    trailing = {
        "media",
        "wifi",
        "volume",
        "battery-details",
        "clock",
        "control-center",
    },
    priority = {
        "workspaces",
        "control-center",
        "clock",
        "battery-details",
        "active-window",
        "wifi",
        "volume",
        "media",
        "scratchpads",
    },
    hiddenBarWidget = "hidden-bar",
    systemStatsWidget = "system-stats",
    island = {
        root = "focus-ribbon",
        displays = "all",
        width = 620,
        height = 200,
        fullscreen = "hide",
    },
    workspaceBar = {
        position = "overlappingMenuBar",
        height = 29,
        fullWidth = true,
        reserveLayoutSpace = true,
        transparentBackground = false,
        backgroundOpacity = 1.0,
        showItemBackgrounds = false,
        showAccentHighlights = true,
        solidBlackBackground = true,
        showLabels = true,
        showFloatingWindows = true,
        xOffset = 0,
        yOffset = 0,
        systemStatsButton = false,
    },
}
