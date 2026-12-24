local MAX_WARPS = 20
local config_file = jot.data() .. "/warp.points"
local warp = { count= 0, points={} }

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

-- saves warp points, after each change and before Jot closes
function save_warps()
	jot.write(config_file, warps_to_string())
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

	local path = jot.ask("Warp path: ", jot.cwd())
	if not path or path == "" then return end
	points[place] = path
	warp["count"] = warp["count"] + 1
	save_warps()
end

function swap_warp_positions(a, b)
	if points[a] == nil or points[b] == nil then
		return jot.print("E-Warp: usage: warp swap 1 3")
	end
	points[a], points[b] = points[b], points[a]
	save_warps()
end

-- warps to a specific point
function warp_to(index)
	local path = warp["points"][index]
	if not path then return end
	jot.cmd("cd " .. path)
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

-- Initialization
string_to_warps(jot.read(config_file) or "")

-- Registration
jot.command("warp", function(arg)
	local what, rest = arg:match("^(%S*)%s*(.-)%s*$")
	if what == "add" then
		add_warp_point()
	elseif what == "remove" then
		remove_warp_point(tonumber(rest))
	elseif what == "swap" then
		local a, b = rest:match("^(%d+)%s+(%d+)$")
		swap_warp_positions(tonumber(a), tonumber(b))
	elseif what == "show" then
		draw_ui()
	else
		warp_to(tonumber(what))
	end
end)

-- Events
jot.on("quit", save_warps)
