--- @since 26.5.6
--- @sync entry

local function entry(_, job)
	local mode = job.args[1]
	local pref = cx.active.pref

	if mode == "linemode" then
		-- zl: toggle size <-> mtime (Nerd Font icons are always shown natively)
		if pref.linemode == "mtime" then
			ya.emit("linemode", { "size" })
		else
			ya.emit("linemode", { "mtime" })
		end
	elseif mode == "sort-name" then
		-- zo: toggle mtime (newest first) <-> alphabetical
		if pref.sort_by == "mtime" then
			ya.emit("sort", { "alphabetical", reverse = false })
		else
			ya.emit("sort", { "mtime", reverse = true })
		end
	elseif mode == "sort-natural" then
		-- zz: toggle mtime (newest first) <-> natural + size linemode
		if pref.sort_by == "mtime" then
			ya.emit("linemode", { "size" })
			ya.emit("sort", { "natural", reverse = false })
		else
			ya.emit("sort", { "mtime", reverse = true })
		end
	elseif mode == "sort-natural-mtime" then
		-- zZ: toggle (mtime newest first + mtime linemode) <-> (natural + size linemode)
		if pref.sort_by == "mtime" then
			ya.emit("linemode", { "size" })
			ya.emit("sort", { "natural", reverse = false })
		else
			ya.emit("linemode", { "mtime" })
			ya.emit("sort", { "mtime", reverse = true })
		end
	elseif mode == "sort-reverse" then
		-- ,r: toggle reverse on current sort_by (like Ranger `or`)
		ya.emit("sort", { pref.sort_by, reverse = not pref.sort_reverse })
	end
end

return { entry = entry }
