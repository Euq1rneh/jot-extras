local MAX_WARPS = 20
local opts = ...
local config_file = jot.data() .. "/points.warp"
local warp_files_path = jot.data() .. "/files.warp"
local warp = { count= 0, points={} }
local warp_files = {}

-- finds all files that are open currently to associate with a given workspace
function open_files()
	local files = {}
	for _, buf in ipairs(jot.bufs()) do
		if buf.path then files[#files + 1] = buf.path end      -- skips buffers without a file
	end
	return files
end

function buffers_to_string()
	local lines = {}
	for warp, files in pairs(warp_files) do
		lines[#lines + 1] = warp
		for _, file in ipairs(files) do
			lines[#lines + 1] = "\t" .. file
		end
	end
	return table.concat(lines, "\n")
end

function files_for_warp(warp_path)
	local files = open_files()
	warp_files[warp_path] = files -- { "foo/bar": ["path1", "path2", ...]}
end

function warps_to_string()
	local lines = {}
	for i, path in ipairs(points) do
		lines[i] = path or "-"                    -- "-" is an empty place
	end
	return table.concat(lines, "\n")
end

function string_to_warps(str)
	points = {}
	count = 0
	for path in str:gmatch("[^\r\n]+") do
		if path == "-" then
			points[#points + 1] = false
		else
			points[#points + 1] = path
			count = count + 1
		end
	end
	
	warp["points"] = points
	warp["count"] = count
end

function string_to_files(str)
	local result = {}
	local current = nil
	
	for line in str:gmatch("[^\r\n]+") do
		local file = line:match("^\t(.*)")
		if file then 
			if current and file ~= "" then 
				table.insert(result[current], file)
			end
		else
			current = line
			result[current] = result[current] or {}
		end
	end
	
	warp_files = result
end

-- saves warp points, after each change and before Jot closes
function save_warps()
	jot.write(config_file, warps_to_string())
	if opts.buffers then 
		files_for_warp(jot.cwd())
		jot.write(warp_files_path, buffers_to_string())
	end
end

-- removes a warp point from the list
function remove_warp_point(index)
	if not warp["points"][index] then return end
	
	warp["points"][index] = false
	warp["count"] = warp["count"] - 1
	save_warps()
end

-- adds a warp point to the list
function add_warp_point()
	local place = #points + 1
	for i, path in ipairs(points) do
		if not path then place = i break end
	end
	if place > MAX_WARPS then
		return jot.print("E-Warp: Cannot add more than " .. MAX_WARPS .. " warp points")
	end

	local path = jot.ask("Add Warp: ", jot.cwd(), {complete="dir"})
	if not path or path == "" then return end
	points[place] = path
	warp["count"] = warp["count"] + 1
	save_warps()
end

function swap_warp_positions(a, b)
	if points[a] == nil or points[b] == nil then
		return jot.print("E-Warp: usage: warpSwap 1 3")
	end
	points[a], points[b] = points[b], points[a]
	save_warps()
end

-- warps to a specific point
function warp_to(index)
	local path = warp["points"][index]
	if not path then 
		return 
	end
	
	if opts.buffers then
		files_for_warp(jot.cwd())
	end
	
	jot.cmd("cd " .. path)
	if opts.buffers then
		local files = warp_files[jot.cwd()] or {}
		local wanted = {}
		
		for _, file in ipairs(files) do
			wanted[file] = true 
		end
		
		for _, buf in ipairs(jot.bufs()) do 
			if buf.path and not wanted[buf.path] and not buf:changed() then
				buf:switch()
				jot.cmd("bd")
			end
		end
		
		for _, file in ipairs(files) do
			jot.open(file)
		end
	end
	
	save_warps()
	jot.print("Warped to ".. path)
end

function draw(w)
	local lines = {}
	for i, path in ipairs(points) do
		lines[i] = path and string.format("%2d  %s", i, path) or ""
	end
	w:set(lines)
	for i, path in ipairs(points) do
		if path then w:color(i, 1, 2, "keyword") end
	end
end

function draw_ui()
	local w = jot.window({ cols = 60, rows = 10, title = "Warps", title_pos = "left", padding = { 0, 1 }, footer = "Enter: warp  Alt+ ↑↓: swap  r: remove", footer_pos = "right" })
	draw(w)

	local at = 1
	while true do
		w:select(at)
		local ev = jot.wait(w)
		if ev.key == "escape" or ev.outside then return end
		if ev.key == "alt+down" and at < #points then
			swap_warp_positions(at, at + 1)
			at = at + 1
			draw(w)
		end
		if ev.key == "alt+up" and at > 1 then
			swap_warp_positions(at, at - 1)
			at = at - 1
			draw(w)
		end
		if ev.key == "r" then 
			remove_warp_point(at) 
			draw(w)
		end
		if ev.key == "down" then at = math.min(at + 1, #points) end
		if ev.key == "up" then at = math.max(at - 1, 1) end
		-- if ev.wheel then at = math.max(1, math.min(at + ev.wheel, #points)) end
		if ev.line then at = ev.line end
		if ev.key == "enter" or (ev.click and ev.line) then return warp_to(at) end
	end
end

function destroy_warps()
	points = {}
	warp = { count= 0, points={} }
	warp_files = {}
	
	save_warps() --overrides the files stupid but works
end

-- Initialization
string_to_warps(jot.read(config_file) or "")
string_to_files(jot.read(warp_files_path) or "")
-- Registration
jot.command("warp", function(arg) 
	local a = arg:match("^(%d+)")
	warp_to(tonumber(a))
end)
jot.command ("warpAdd", add_warp_point)
jot.command("warpShow", draw_ui)
jot.command("warpRemove", function(arg) 
	remove_warp_point(tonumber(arg))
end)
jot.command("warpSwap", function(arg)
	local a, b = arg:match("^(%d+)%s+(%d+)$")
	swap_warp_positions(tonumber(a), tonumber(b))
end)
jot.command("warpReset", destroy_warps)

-- jot.command("warp", function(arg)
-- 	local what, rest = arg:match("^(%S*)%s*(.-)%s*$")
-- 	if what == "add" then
-- 		add_warp_point()
-- 	elseif what == "remove" then
-- 		remove_warp_point(tonumber(rest))
-- 	elseif what == "swap" then
-- 		local a, b = rest:match("^(%d+)%s+(%d+)$")
-- 		swap_warp_positions(tonumber(a), tonumber(b))
-- 	elseif what == "show" then
-- 		draw_ui()
-- 	else
-- 		warp_to(tonumber(what))
-- 	end
-- end)

-- Events
jot.on("quit", save_warps)
