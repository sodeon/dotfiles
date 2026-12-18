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
            title = "Maximum title width",
            default = 520,
            min = 40,
            max = 1000,
            step = 10,
        },
    },
}
