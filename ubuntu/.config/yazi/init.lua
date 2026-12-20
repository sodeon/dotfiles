-- Yazi init.lua (ported from Ranger setup for Ubuntu 26.04 + Hyprland + foot)

-- Async Git status icons in file list (replaces synchronous Ranger vcs_aware)
require("git"):setup {
	order = 1500,
}

-- `l` enters directories or opens (single/multi-selected) files, like Ranger
require("smart-enter"):setup {
	open_multi = true,
}

-- Start in 2-pane layout [0, 45, 55], while `za` toggles 3-pane [15, 45, 55]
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

-- Persistent single-key + fzf bookmarks (imported from ~/.local/share/ranger/bookmarks)
require("yamb"):setup {
	path = os.getenv("HOME") .. "/.config/yazi/bookmark",
	cli = "fzf",
	jump_notify = false,
	keys = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ",
}

-- Remove outer left/right terminal edge padding, row pill padding & file icons (like Ranger); keep 1-col gap between panes
function Entity:padding() return "" end
function Entity:icon() return "" end
function Linemode:padding() return "" end

function Tab:build()
	local c = self._chunks
	local parent_r  = (c[1].w > 0 and (c[2].w > 0 or c[3].w > 0)) and 1 or 0
	local current_r = (c[2].w > 0 and c[3].w > 0) and 1 or 0
	self._children = {
		Parent:new(c[1]:pad(ui.Pad(0, parent_r, 0, 0)), self._tab),
		Current:new(c[2]:pad(ui.Pad(0, current_r, 0, 0)), self._tab),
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
	local len = h and (h:size() or h.cha.len) or 0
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
