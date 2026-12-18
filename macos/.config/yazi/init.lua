-- Yazi init.lua (ported from Ubuntu Yazi setup for macOS + Ghostty)

-- Async Git status icons in file list (replaces synchronous Ranger vcs_aware)
require("git"):setup {
	order = 1500,
}

-- `l` enters directories or opens (single/multi-selected) files, like Ranger
require("smart-enter"):setup {
	open_multi = true,
}

-- Start in 2-pane layout [0, 50, 50] (50:50), while `za` toggles 3-pane [15, 50, 50]
require("toggle-pane"):entry("min-parent")

-- Media preview (thumbnail + clean metadata, keeping codec / bit depth / transfer curve)
require("mediainfo"):setup {
	skip_labels = {
		"Complete name",
		"CompleteName_Last",
		"Unique ID",
		"File size",
		"Format/Info",
		"Codec ID/Info",
		"MD5 of the unencoded content",
		"Writing application",
		"Writing library",
		"Encoded date",
		"Tagged date",
	},
	skip_section_labels = {},
}

-- Persistent single-key + fzf bookmarks
require("yamb"):setup {
	path = os.getenv("HOME") .. "/.config/yazi/bookmark",
	cli = "fzf",
	jump_notify = false,
	keys = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ",
}

-- Keep 1-col left margin on the left pane (also gives Markers column 0 without overlapping text)
-- and 1-col gap between panes; remove right terminal edge padding, row pill padding & file icons (like Ranger)
function Entity:padding() return "" end
function Entity:icon() return "" end
function Linemode:padding() return "" end

function Tab:build()
	local c = self._chunks
	local parent_l  = (c[1].w > 0) and 1 or 0
	local parent_r  = (c[1].w > 0 and c[2].w == 0 and c[3].w > 0) and 1 or 0
	local current_l = (c[2].w > 0) and 1 or 0
	local current_r = (c[2].w > 0 and c[3].w > 0) and 1 or 0
	self._children = {
		Parent:new(c[1]:pad(ui.Pad(0, parent_r, 0, parent_l)), self._tab),
		Current:new(c[2]:pad(ui.Pad(0, current_r, 0, current_l)), self._tab),
		Preview:new(c[3], self._tab),
		Rails:new(c, self._tab),
		Markers:new(c, self._tab),
	}
end

-- Hide standalone left-aligned tab bar; render subtle, no-bg tabs on the right of Header
Tabs.height = function() return 0 end

Header:children_add(function()
	if #cx.tabs <= 1 then
		return ""
	end
	local spans = {}
	for i = 1, #cx.tabs do
		local name = ui.truncate(cx.tabs[i].name, { max = 18 })
		if i == cx.tabs.idx then
			spans[#spans + 1] = ui.Span(string.format(" %s ", name)):style(th.tabs.active)
		else
			spans[#spans + 1] = ui.Span(string.format(" %s ", name)):style(th.tabs.inactive)
		end
	end
	return ui.Line(spans)
end, 1500, Header.RIGHT)

-- Minimal status bar:
-- 1. Hide "NOR" in normal mode (only show SEL / UNS during visual selection)
function Status:mode()
	if not self._tab.mode.is_select and not self._tab.mode.is_unset then
		return ""
	end
	local mode = tostring(self._tab.mode):sub(1, 3):upper()
	return ui.Span(mode .. " "):style(self:style().main)
end

-- 2. Clean file size without white/gray pill padding
function Status:length()
	local h = self._current.hovered
	local len = h and h.cha.len or 0
	return ui.Span(ya.readable_size(len) .. " "):style(self:style().alt)
end

-- 3. Remove percentage (Top / Bot / xx%) on bottom right
Status:children_remove(5, Status.RIGHT)

-- 4. Compact position (cur/total) flush right without pill background
function Status:position()
	local cursor = self._current.cursor
	local length = #self._current.files
	return ui.Span(string.format(" %d/%d", math.min(cursor + 1, length), length)):style(self:style().main)
end

-- 5. Show symlink target in status bar (like Ranger)
Status:children_add(function(self)
	local h = self._current.hovered
	if h and h.link_to then
		return " -> " .. tostring(h.link_to)
	else
		return ""
	end
end, 3300, Status.LEFT)

-- 6. Show hovered file modified time (YYYY-MM-DD HH:MM) on bottom right before permissions
Status:children_add(function(self)
	local h = self._current.hovered
	local time = h and math.floor(h.cha.mtime or 0) or 0
	if time == 0 then
		return ""
	end
	return ui.Span(os.date("%Y-%m-%d %H:%M", time) .. "  "):style(self:style().alt)
end, 500, Status.RIGHT)

-- 7. Dynamic compact path in terminal title (UTF-8 safe).
-- Keeps "Yazi: " prefix internally so OmniWM routes Yazi to WS 3;
-- OmniWM's active-window widget strips "Yazi: " so the Top Bar shows only the clean path.
local function compact_cwd(raw)
	if not raw or raw == "" then
		return ""
	end
	local home = os.getenv("HOME")
	local prefix = ""
	local rest = raw
	if home and raw == home then
		return "~"
	elseif home and raw:sub(1, #home + 1) == home .. "/" then
		prefix = "~"
		rest = raw:sub(#home + 2)
	elseif raw == "/" then
		return "/"
	elseif raw:sub(1, 1) == "/" then
		prefix = ""
		rest = raw:sub(2)
	end

	local parts = {}
	for seg in rest:gmatch("[^/]+") do
		parts[#parts + 1] = seg
	end

	local n = #parts
	if n > 2 then
		for i = 1, n - 2 do
			local seg = parts[i]
			if seg:sub(1, 1) == "." and #seg > 1 then
				local ch = seg:sub(2):match("^[\0-\x7F\xC2-\xF4][\x80-\xBF]*") or ""
				parts[i] = "." .. ch
			else
				parts[i] = seg:match("^[\0-\x7F\xC2-\xF4][\x80-\xBF]*") or seg
			end
		end
	end

	local joined = table.concat(parts, "/")
	if prefix == "~" then
		return "~/" .. joined
	else
		return "/" .. joined
	end
end

ps.sub("ind-app-title", function(body)
	local cwd = cx and cx.active and cx.active.current and tostring(cx.active.current.cwd) or ""
	body.value = "Yazi: " .. compact_cwd(cwd)
	return body
end)
