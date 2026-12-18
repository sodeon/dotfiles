return {
    options = {
        display = {
            type = "choice",
            title = "Show",
            default = "text_only",
            choices = { "icon_and_text", "icon_only", "text_only" },
        },
        maxWidth = {
            type = "number",
            title = "Maximum title width (0 = auto)",
            default = 0,
            min = 0,
            max = 1200,
            step = 10,
        },
    },
}
