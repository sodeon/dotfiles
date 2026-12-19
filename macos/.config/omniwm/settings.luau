--!strict
-- OmniWM v0.9.5 configuration — MacBook Air 100% full-screen minimalist profile
-- Ported from ~/code/dotfiles/ubuntu/.config/hypr/ (zero animations, zero gaps, zero borders)

local settings: OmniWMSettings = {
    general = {
        animationSpeed = 0,
        animationsEnabled = false,
        defaultLayoutType = "niri",
        focusBorderFadeIn = false,
        hotkeysEnabled = true,
        ipcEnabled = true,
        slideWorkspaceSwitches = false,
        workspaceAutoBackAndForth = false,
        workspaceSwitchWrapAround = false,
        restoreReopenedAppWindows = false,
        showSecureInputExplanation = false,
        preventSleepEnabled = false,
        updateChecksEnabled = true,
    },

    gaps = {
        size = 0,
        fullscreenUsesOuterGaps = false,
        outer = {
            top = 0,
            bottom = 0,
            left = 0,
            right = 0,
        },
    },

    borders = {
        enabled = false,
        width = 0,
        inactiveWindowDimming = {
            enabled = false,
        },
    },

    appearance = {
        tabRailMode = "overlay",
        tabRailAppIcons = false,
    },

    dwindle = {
        defaultSplitRatio = 1.0,
        smartSplit = false,
        splitWidthMultiplier = 1.0,
        singleWindowFit = "fill",
        useGlobalGaps = true,
    },

    niri = {
        defaultContainerPrimarySpan = 1.0,
        containerPrimarySpanPresets = { 1.0, 0.5 },
        singleWindowFit = "fill",
        visibleContainerCount = 1,
        centerFocusedColumn = "always",
        alwaysCenterSingleColumn = true,
        edgeGaps = false,
        edgePeekPercent = 0,
        infiniteLoop = true,
        keepStripEndsOnScreen = true,
        resizeStepPercent = 10,
    },

    gestures = {
        -- 3-finger horizontal swipe -> handled by trackpad-mru-swipe (MRU back-and-forth)
        -- 3-finger vertical up -> macOS native Mission Control (down disabled in macOS Dock prefs)
        -- 4-finger horizontal -> Niri scroll
        workspaceSwipeEnabled = false,
        workspaceSwipeAxis = "horizontal",
        workspaceSwipeFingerCount = 3,
        workspaceSwipeEdgeBehavior = "none",
        overviewGestureEnabled = false,
        overviewGestureFingerCount = 3,
        scrollEnabled = true,
        fingerCount = 4,
        trackpadScrollStyle = "snap",
    },

    overview = {
        enabled = true,
    },

    -- OmniWM Notch-aware Top Bar (solid pitch-black #000000 in the 32px notch zone)
    workspaceBar = {
        enabled = true,
        position = "overlappingMenuBar",
        height = 29,
        fullWidth = true,
        fullWidthNotchMode = "splitAroundNotch",
        reserveLayoutSpace = true,
        transparentBackground = false,
        backgroundOpacity = 1.0,
        showItemBackgrounds = false,
        showAccentHighlights = true,
        solidBlackBackground = true,
        showLabels = true,
        hideEmptyWorkspaces = true,
        showFloatingWindows = true,
        systemStatsButton = false,
        xOffset = 0,
        yOffset = 0,
    },

    statusBar = {
        enabled = false,
    },

    -- Built-in libghostty dropdown terminal (replaces Hyprland toggleNotebook)
    quakeTerminal = {
        enabled = true,
        provider = "ghostty",
        position = "center",
        widthPercent = 76,
        heightPercent = 68,
        autoHide = true,
        opacity = 0.94,
        animationDuration = 0,
    },

    clipboard = {
        historyEnabled = false,
    },

    -- Preserve native macOS Cmd+Tab / Option+Tab behavior
    windowSwitcher = {
        enabled = false,
        commandTab = "disabled",
        optionTab = "disabled",
    },

    focus = {
        followsMouse = false,
        moveMouseToFocusedWindow = false,
    },

    scratchpads = {
        labels = {
            ["1"] = "Scratch",
        },
    },

    -- Workspaces 1-9 (clean semantic names; compact=true hides app icons so active-window gets max width)
    workspaces = {
        { id = "10000000-0000-4000-8000-000000000001", name = "1", displayName = "Web",     layoutType = "niri",    monitorAssignment = { type = "main" } },
        { id = "10000000-0000-4000-8000-000000000002", name = "2", displayName = "Term",    layoutType = "dwindle", monitorAssignment = { type = "main" } },
        { id = "10000000-0000-4000-8000-000000000003", name = "3", displayName = "File",    layoutType = "niri",    monitorAssignment = { type = "main" } },
        { id = "10000000-0000-4000-8000-000000000004", name = "4", displayName = "Code",    layoutType = "niri", monitorAssignment = { type = "main" } },
        { id = "10000000-0000-4000-8000-000000000005", name = "5", displayName = "5",       layoutType = "niri", monitorAssignment = { type = "main" } },
        { id = "10000000-0000-4000-8000-000000000006", name = "6", displayName = "6",       layoutType = "niri", monitorAssignment = { type = "main" } },
        { id = "10000000-0000-4000-8000-000000000007", name = "7", displayName = "7",       layoutType = "niri", monitorAssignment = { type = "main" } },
        { id = "10000000-0000-4000-8000-000000000008", name = "8", displayName = "8",       layoutType = "niri", monitorAssignment = { type = "main" } },
        { id = "10000000-0000-4000-8000-000000000009", name = "9", displayName = "Viewer",  layoutType = "niri", monitorAssignment = { type = "main" } },
    },

    -- Clear default Option+... hotkeys so Ghostty/Vim/tmux Left Option+hjkl & macOS shortcuts stay clean;
    -- all active hotkeys are defined in init.luau and triggered via Karabiner's Left Cmd layer.
    hotkeys = {},
}

return settings
