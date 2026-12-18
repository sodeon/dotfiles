--- @since 26.5.6
-- Camera RAW previewer (instant embedded JPEG via exiftool) + EXIF Spotter for RAW & images

local M = {}

local EXIF_TAGS = {
	{ "Model", "Camera" },
	{ "LensModel", "Lens" },
	{ "FocalLength", "Focal" },
	{ "FNumber", "Aperture" },
	{ "ExposureTime", "Shutter" },
	{ "ISO", "ISO" },
	{ "ExposureCompensation", "ExpComp" },
	{ "ImageSize", "Size" },
	{ "ColorSpace", "ColorSpace" },
	{ "ProfileDescription", "Profile" },
	{ "DateTimeOriginal", "Taken" },
}

local function read_exif(path)
	local args = { "-j", "-q", "-q" }
	for _, t in ipairs(EXIF_TAGS) do
		args[#args + 1] = "-" .. t[1]
	end
	args[#args + 1] = tostring(path)

	local output, err = Command("exiftool"):arg(args):output()
	if not output or not output.status.success then
		return nil, err
	end
	local decoded = ya.json_decode(output.stdout)
	if type(decoded) ~= "table" or type(decoded[1]) ~= "table" then
		return nil
	end
	return decoded[1]
end

local function exif_lines(meta)
	local lines = {}
	if not meta then
		return lines
	end
	for _, t in ipairs(EXIF_TAGS) do
		local v = meta[t[1]]
		if v ~= nil and tostring(v) ~= "" then
			if t[1] == "FNumber" then
				v = "f/" .. tostring(v)
			elseif t[1] == "ISO" then
				v = "ISO " .. tostring(v)
			end
			lines[#lines + 1] = { t[2], tostring(v) }
		end
	end
	return lines
end

function M:preload(job)
	local cache = ya.file_cache(job)
	if not cache then
		return true
	end
	local cha = fs.cha(cache)
	if cha and cha.len > 0 then
		return true
	end

	-- Fast path: extract embedded PreviewImage (fallback to JpgFromRaw)
	for _, tag in ipairs { "-PreviewImage", "-JpgFromRaw", "-ThumbnailImage" } do
		local output = Command("exiftool"):arg({ "-b", tag, tostring(job.file.path) }):output()
		if output and output.status.success and #output.stdout > 1024 then
			local f = io.open(tostring(cache), "wb")
			if f then
				f:write(output.stdout)
				f:close()
				return true
			end
		end
	end

	-- Fallback to ImageMagick if no embedded JPEG exists
	return require("magick"):preload(job)
end

function M:peek(job)
	local start, cache = os.clock(), ya.file_cache(job)
	if not cache then
		return
	end

	local ok, err = self:preload(job)
	if not ok or err then
		return ya.preview_widget(job, err)
	end

	ya.sleep(math.max(0, rt.preview.image_delay / 1000 + start - os.clock()))

	local meta = read_exif(job.file.path)
	local pairs_list = exif_lines(meta)
	local meta_h = math.min(#pairs_list + 1, math.max(0, math.floor(job.area.h * 0.35)))

	local img_area = job.area
	if meta_h >= 2 and job.area.h > 10 then
		img_area = ui.Rect {
			x = job.area.x,
			y = job.area.y,
			w = job.area.w,
			h = job.area.h - meta_h,
		}
		local text_area = ui.Rect {
			x = job.area.x,
			y = job.area.y + img_area.h,
			w = job.area.w,
			h = meta_h,
		}
		local ui_lines = {}
		for i = 1, math.min(#pairs_list, meta_h) do
			local kv = pairs_list[i]
			ui_lines[#ui_lines + 1] = ui.Line {
				ui.Span(string.format("%-11s ", kv[1] .. ":")):fg("green"),
				ui.Span(kv[2]):fg("blue"),
			}
		end
		ya.preview_widget(job, ui.Text(ui_lines):area(text_area))
	end

	local _, img_err = ya.image_show(cache, img_area)
	if img_err then
		ya.preview_widget(job, img_err)
	end
end

function M:seek() end

function M:spot(job)
	local rows = {}
	local info = ya.image_info(Url(job.file.path))
	if info then
		rows[#rows + 1] = ui.Row({ "Image" }):style(ui.Style():fg("green"))
		rows[#rows + 1] = ui.Row { "  Format:", tostring(info.format) }
		rows[#rows + 1] = ui.Row { "  Size:", string.format("%dx%d", info.w, info.h) }
		rows[#rows + 1] = ui.Row { "  Color:", tostring(info.color) }
	end

	local meta = read_exif(job.file.path)
	local pairs_list = exif_lines(meta)
	if #pairs_list > 0 then
		if #rows > 0 then
			rows[#rows + 1] = ui.Row {}
		end
		rows[#rows + 1] = ui.Row({ "EXIF" }):style(ui.Style():fg("green"))
		for _, kv in ipairs(pairs_list) do
			rows[#rows + 1] = ui.Row { "  " .. kv[1] .. ":", kv[2] }
		end
	end

	rows[#rows + 1] = ui.Row {}
	local all_rows = ya.list_merge(rows, require("file"):spot_base(job))
	local h = math.min(#all_rows + 4, 28)

	ya.spot_table(
		job,
		ui.Table(all_rows)
			:area(ui.Pos { "center", w = 68, h = h })
			:row(job.skip)
			:row(1)
			:col(1)
			:col_style(th.spot.tbl_col)
			:cell_style(th.spot.tbl_cell)
			:widths { ui.Constraint.Length(15), ui.Constraint.Fill(1) }
	)
end

return M
