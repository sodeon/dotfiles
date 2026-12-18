-- Pitch-black blank Top Bar profile for immersive fullscreen viewing (mpv, photo viewers, Lightroom Tab+f)
-- Keeps OmniWM's overlappingMenuBar active so macOS's native menu bar stays hidden at Y = -29,
-- while rendering zero widgets/text on a solid #000000 notch bar.

return {
    theme = "native",
    leading = {},
    center = {},
    trailing = {},
    priority = {},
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
