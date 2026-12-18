--- @since 26.5.6
-- Enhanced Video Spotter: shows codec, FPS, bit depth, color transfer/primaries/space (S-Log3/HDR/BT.709)

local M = {}

local function format_fps(rate)
	if not rate or rate == "" or rate == "0/0" then
		return nil
	end
	local num, den = rate:match("^(%d+)/(%d+)$")
	if num and den and tonumber(den) > 0 then
		local val = tonumber(num) / tonumber(den)
		if math.abs(val - math.floor(val + 0.5)) < 0.01 then
			return string.format("%d fps", math.floor(val + 0.5))
		end
		return string.format("%.3f fps", val)
	end
	return rate
end

local function format_bitrate(bps)
	local n = tonumber(bps)
	if not n or n <= 0 then
		return nil
	end
	if n >= 1000000 then
		return string.format("%.1f Mbps", n / 1000000)
	end
	return string.format("%.0f kbps", n / 1000)
end

function M:spot(job)
	local output = Command("ffprobe"):arg({
		"-v", "quiet",
		"-show_entries",
		"format=duration,bit_rate:stream=codec_type,codec_name,profile,width,height,r_frame_rate,pix_fmt,bits_per_raw_sample,color_transfer,color_primaries,color_space,color_range,channels,sample_rate",
		"-of", "json=c=1",
		tostring(job.file.path),
	}):output()

	local rows = {}
	if output and output.status.success then
		local meta = ya.json_decode(output.stdout)
		if type(meta) == "table" then
			local fmt = meta.format or {}
			local dur = tonumber(fmt.duration) or 0
			rows[#rows + 1] = ui.Row({ "Video" }):style(ui.Style():fg("green"))
			rows[#rows + 1] = ui.Row {
				"  Duration:",
				string.format("%d:%02d:%02d", math.floor(dur / 3600), math.floor((dur % 3600) / 60), math.floor(dur % 60)),
			}
			local br = format_bitrate(fmt.bit_rate)
			if br then
				rows[#rows + 1] = ui.Row { "  Bitrate:", br }
			end

			for _, s in ipairs(meta.streams or {}) do
				if s.codec_type == "video" then
					local codec = s.codec_name or "?"
					if s.profile then
						codec = codec .. " (" .. s.profile .. ")"
					end
					rows[#rows + 1] = ui.Row { "  Codec:", codec }
					if s.width and s.height then
						local dim = string.format("%dx%d", s.width, s.height)
						local fps = format_fps(s.r_frame_rate)
						if fps then
							dim = dim .. " @ " .. fps
						end
						rows[#rows + 1] = ui.Row { "  Resolution:", dim }
					end
					if s.pix_fmt then
						local pf = s.pix_fmt
						if s.bits_per_raw_sample then
							pf = pf .. " (" .. s.bits_per_raw_sample .. "-bit)"
						end
						rows[#rows + 1] = ui.Row { "  PixelFmt:", pf }
					end
					if s.color_transfer then
						rows[#rows + 1] = ui.Row { "  Transfer:", s.color_transfer }
					end
					if s.color_primaries then
						rows[#rows + 1] = ui.Row { "  Primaries:", s.color_primaries }
					end
					if s.color_space then
						local cs = s.color_space
						if s.color_range then
							cs = cs .. " (" .. s.color_range .. ")"
						end
						rows[#rows + 1] = ui.Row { "  ColorSpace:", cs }
					end
				elseif s.codec_type == "audio" then
					local a = s.codec_name or "?"
					if s.channels then
						a = a .. " " .. tostring(s.channels) .. "ch"
					end
					if s.sample_rate then
						a = a .. " " .. tostring(math.floor(tonumber(s.sample_rate) / 1000)) .. "kHz"
					end
					rows[#rows + 1] = ui.Row { "  Audio:", a }
				end
			end
		end
	end

	rows[#rows + 1] = ui.Row {}
	local all_rows = ya.list_merge(rows, require("file"):spot_base(job))
	local h = math.min(#all_rows + 4, 26)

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
