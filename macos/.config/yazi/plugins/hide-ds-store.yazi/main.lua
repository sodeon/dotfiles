--- @since 26.8.15
--- @sync entry
--- @sync peek
-- Hide macOS Finder clutter files (.DS_Store, .localized) even when show_hidden = true:
-- 1. Current pane: auto-apply a Rust-compatible complement regex via `filter_do` on cd/tab/startup,
--    suppress the internal filter label in Header:flags(), and keep <Esc> from revealing them.
-- 2. Preview pane: skip hidden names when previewing directories.

local M = {}

-- Exact filenames to hide (case-insensitive)
local HIDDEN_NAMES = {
	".ds_store",
	".localized",
}

local HIDDEN_SET = {}
for _, name in ipairs(HIDDEN_NAMES) do
	HIDDEN_SET[name:lower()] = true
end

local function escape_class_char(ch)
	if ch == "\\" or ch == "]" or ch == "[" or ch == "-" or ch == "^" then
		return "\\" .. ch
	end
	return ch
end

local function escape_lit_char(ch)
	if ch:match("[\\.%^%$%*%+%?%(%)%[%]%{%}|]") then
		return "\\" .. ch
	end
	return ch
end

-- Build a Rust-regex (no lookahead) matching every filename NOT in `names` (case-insensitive)
local function build_exclude_regex(names)
	local root = { children = {}, terminal = false }
	for _, raw in ipairs(names) do
		local s = raw:lower()
		local node = root
		for i = 1, #s do
			local ch = s:sub(i, i)
			if not node.children[ch] then
				node.children[ch] = { children = {}, terminal = false }
			end
			node = node.children[ch]
		end
		node.terminal = true
	end

	local function compile(node, depth)
		local keys = {}
		for ch in pairs(node.children) do
			keys[#keys + 1] = ch
		end
		table.sort(keys)

		local alts = {}
		if depth > 0 and not node.terminal then
			alts[#alts + 1] = "$"
		end
		if #keys == 0 then
			alts[#alts + 1] = ".+"
		else
			local cls = {}
			for _, ch in ipairs(keys) do
				cls[#cls + 1] = escape_class_char(ch)
			end
			alts[#alts + 1] = "[^" .. table.concat(cls) .. "]"
			for _, ch in ipairs(keys) do
				alts[#alts + 1] = escape_lit_char(ch) .. "(?:" .. compile(node.children[ch], depth + 1) .. ")"
			end
		end
		return table.concat(alts, "|")
	end

	return "^(?:" .. compile(root, 0) .. ")"
end

local EXCLUDE_FILTER = build_exclude_regex(HIDDEN_NAMES)

local function is_hidden_clutter(name)
	return type(name) == "string" and HIDDEN_SET[name:lower()] == true
end

local function apply_if_unfiltered()
	local tab = cx and cx.active
	if not tab or not tab.current or not tab.current.files then
		return
	end
	if tab.current.files.filter == nil then
		ya.emit("filter_do", { EXCLUDE_FILTER, insensitive = true })
	end
end

function M:setup()
	-- Apply on startup, directory changes, and tab switches (without clobbering user `z f` filters)
	ya.emit("filter_do", { EXCLUDE_FILTER, insensitive = true })
	ps.sub("cd", apply_if_unfiltered)
	ps.sub("tab", apply_if_unfiltered)

	-- Hide the internal exclude regex from Header:flags(), while still displaying user filters
	function Header:flags()
		local cwd = self._current.cwd
		local filter = self._current.files.filter
		local finder = self._tab.finder
		local t = {}

		if cwd.spec.is_search then
			t[#t + 1] = string.format("search: %s", cwd.spec.domain)
		end
		if filter and tostring(filter) ~= EXCLUDE_FILTER then
			t[#t + 1] = string.format("filter: %s", filter)
		end
		if finder then
			t[#t + 1] = string.format("find: %s", finder)
		end

		return #t == 0 and "" or string.format(" (%s)", table.concat(t, ", "))
	end

	-- Show "No items" instead of "No filter results" when only our internal exclude filter is active
	function Current:empty()
		local s
		local filter = self._folder.files.filter
		if filter and tostring(filter) ~= EXCLUDE_FILTER then
			s = "No filter results"
		else
			local done, err = self._folder.stage()
			s = not done and "Loading..." or not err and "No items" or string.format("Error: %s", err)
		end
		return {
			ui.Text(s):area(self._area):align(ui.Align.CENTER):wrap(ui.Wrap.YES),
			table.unpack(Dnd:new(self._area):redraw()),
		}
	end
end

function M:entry(job)
	local action = job.args and job.args[1]
	if action == "escape" then
		local filter = cx.active.current.files.filter
		-- Clear find/visual/select/search without dropping our internal exclude filter
		ya.emit("escape", { find = true, visual = true, select = true, search = true })
		-- If a user-entered custom filter was active, restore the internal exclude filter
		if filter == nil or tostring(filter) ~= EXCLUDE_FILTER then
			ya.emit("filter_do", { EXCLUDE_FILTER, insensitive = true })
		end
	elseif action == "apply" then
		apply_if_unfiltered()
	end
end

function M:peek(job)
	local folder = cx.active.preview.folder
	if not folder then
		return ya.preview_widget(job, ui.Line("Loading..."):area(job.area):align(ui.Align.CENTER))
	elseif folder.cwd ~= job.file.url then
		return
	end

	local bound = math.max(0, #folder.files - job.area.h)
	if job.skip > bound then
		return ya.emit("peek", { bound, only_if = job.file.url, upper_bound = true })
	end

	if #folder.files == 0 then
		local done, err = folder.stage()
		local s = not done and "Loading..." or not err and "No items" or string.format("Error: %s", err)
		return ya.preview_widget(job, ui.Text(s):area(job.area):align(ui.Align.CENTER):wrap(ui.Wrap.YES))
	end

	local left, right = {}, {}
	local idx = folder.offset + 1
	local total = #folder.files
	while #left < job.area.h and idx <= total do
		local f = folder.files[idx]
		if not is_hidden_clutter(f.name) then
			local entity = Entity:new(f)
			left[#left + 1], right[#right + 1] = entity:redraw(), Linemode:new(f):redraw()
			local max = math.max(0, job.area.w - right[#right]:width())
			left[#left]:truncate { max = max, ellipsis = entity:ellipsis(max) }
		end
		idx = idx + 1
	end

	if #left == 0 then
		return ya.preview_widget(job, ui.Text("No items"):area(job.area):align(ui.Align.CENTER):wrap(ui.Wrap.YES))
	end

	ya.preview_widget(job, {
		ui.List(left):area(job.area),
		ui.Text(right):area(job.area):align(ui.Align.RIGHT),
	})
end

function M:seek(job)
	local folder = cx.active.preview.folder
	if folder and folder.cwd == job.file.url then
		local step = math.floor(job.units * job.area.h / 10)
		local bound = math.max(0, #folder.files - job.area.h)
		ya.emit("peek", {
			ya.clamp(0, cx.active.preview.skip + step, bound),
			only_if = job.file.url,
		})
	end
end

return M
