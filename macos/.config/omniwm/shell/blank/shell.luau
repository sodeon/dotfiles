-- Pitch-black blank Top Bar profile for immersive fullscreen viewing (mpv, photo viewers, YouTube)
-- Keeps OmniWM's overlappingMenuBar active so macOS's native menu bar stays hidden,
-- rendering zero visible widgets on a solid #000000 notch bar while keeping the 0x0 invisible
-- control-center anchor registered so 3-finger MRU swipe & swipe-down dashboard still work.

return {
    theme = "native",
    leading = {},
    center = {},
    trailing = { "control-center" },
    priority = { "control-center" },
    workspaceBar = {
        position = "overlappingMenuBar",
        height = 29,
        fullWidth = true,
        reserveLayoutSpace = true,
        transparentBackground = false,
        backgroundOpacity = 1.0,
        showItemBackgrounds = false,
        showAccentHighlights = false,
        solidBlackBackground = true,
        showLabels = false,
        showFloatingWindows = true,
        xOffset = 0,
        yOffset = 0,
        systemStatsButton = false,
    },
}
