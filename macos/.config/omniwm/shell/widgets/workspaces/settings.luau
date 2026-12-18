return {
    options = {
        indicator = {
            type = "choice",
            title = "Workspace indicator",
            default = "pills",
            choices = { "pills", "underline", "dots", "numbers", "minimal" },
        },
        compact = {
            type = "boolean",
            title = "Compact workspace groups",
            default = true,
        },
        occupiedBackground = {
            type = "boolean",
            title = "Highlight occupied workspaces",
            default = false,
        },
        showColumnGroups = {
            type = "boolean",
            title = "Show Niri column groups",
            default = false,
        },
    },
}
