--- @since 26.5.6

local get_targets = ya.sync(function()
	local urls = {}
	for _, u in pairs(cx.active.selected) do
		urls[#urls + 1] = u
	end
	if #urls == 0 then
		local h = cx.active.current.hovered
		if h then
			urls[1] = h.url
		end
	end
	return urls
end)

local redraw = ya.sync(function()
	ui.render()
end)

local function emit_size(url, size)
	ya.emit("update_files", { op = fs.op("size", { url = url.trail, sizes = { [url.key] = size } }) })
	redraw()
end

local function entry()
	local urls = get_targets()
	if #urls == 0 then
		return
	end

	for _, url in ipairs(urls) do
		local it, size, last = fs.calc_size(url), 0, ya.time()
		while it do
			local chunk = it:recv()
			if not chunk then
				if it.cha and it.cha.is_dir then
					emit_size(url, size)
				end
				break
			end
			size = size + chunk
			local now = ya.time()
			if now >= last + 0.15 then
				last = now
				emit_size(url, size)
			end
		end
	end
end

return { entry = entry }
