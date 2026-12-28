local serializer = require("serialization")
-- local files = require("files")

local MAX_WARPS = 20
local default_opts = {remove_file_on_close = false, save_on_warp = false}
local opts = jot.merge(default_opts, ...)
local config_file = jot.data() .. "/points.warp"
local warps = {}

local autosave_started = false
local running = true -- the plugin is currently running
local saving = false -- is currently saving -> avoid double writes
local dirty = false  -- has been modified and not saved

-- warps = {
-- 		{
--         slot  = 1, -> the number used by :warp and shown in :warpShow
--         name  = "editor", -> it's what's shown when using :warpShow
--         path  = "/home/me/project-a",
--         files = {
--             "/home/me/project-a/main.lua",
--             "/home/me/project-a/README.md",
--         },
--     	},
-- 	...
-- 		{
--         slot  = 3,
--         name  = "home/me/project-a", -> name defaults to the path
--         path  = "/home/me/project-a",
--         files = {
--             "/home/me/project-a/main.lua",
--             "/home/me/project-a/README.md",
--         },
--     	}
-- }

local function clean_path(path)
	return (path:gsub("\\", "/"):gsub("(.)/+$", "%1"))
end

local function is_warp_point(path)
	for i, warp in ipairs(warps) do
		if warp and clean_path(warp["path"]) == clean_path(path) then
			return true, i
		end
	end

	return false, nil
end

-- gives the position in the list of the warp with that slot
local function find_slot(slot)
	for i, warp in ipairs(warps) do
		if warp["slot"] == slot then
			return i
		end
	end

	return nil
end

local function sort_warps()
	table.sort(warps, function(a, b) return a["slot"] < b["slot"] end)
end

local function is_file_in_warp(warp_index, filename)

	for i, file in ipairs(warps[warp_index]["files"]) do
		if file == filename then 
			return true, i
		end
	end

	return false, nil
end

local function remove_file_from_warp(warp_path, name)
	local is_warp, index = is_warp_point(warp_path)
	if not is_warp then return end

	local file_in_warp, file_index = is_file_in_warp(index, name)
	if not file_in_warp then return end

	table.remove(warps[index]["files"], file_index)
end

-- saves warp points
local function save_warps()
	saving = true
	jot.write(config_file, serializer.serialize(warps))
	dirty = false
	saving = false
end

-- removes a warp point from the list
local function remove_warp_point(slot)
	local index = find_slot(slot)
	if not index then return end

	table.remove(warps, index)
	save_warps()
end

-- adds a file to the current warp if the current cwd is a warp
local function add_file_to_warp(filepath)
	local is_warp, index = is_warp_point(jot.cwd())
	if not is_warp then
		jot.print("E-warp: Current directory is not a warp point. Add it first with :warpAdd")
		return
	end

	-- prevent duplicates
	local file_in_warp, _ = is_file_in_warp(index, filepath)
	if file_in_warp then
		jot.print("E-warp: File is already in warp point")
		return
	end

	if not jot.file_exists(filepath) then
		jot.print("E-warp: File no longer exists")
		return
	end

	table.insert(warps[index]["files"], filepath)
	jot.print("Added ".. filepath .. " to warp " .. warps[index]["name"])
end

local function add_current_file_to_warp()
	add_file_to_warp(jot.buf().path)
end

-- adds a warp point to the first free slot
local function add_warp_point()

	for i = 1, MAX_WARPS do
		if not find_slot(i) then
			-- ask what is the path of the warp 
			local path = jot.ask("Add Warp: ", jot.cwd(), {complete="dir"})
			-- no path is provided -> cancel
			if not path or path == "" then
				return
			end
			if is_warp_point(path) then
				jot.print("E-warp: There is already a warp registered to that path")
				return
			end

			table.insert(warps, { slot = i, name = path, path = path, files = {} })
			sort_warps()
			save_warps()
			return
		end
	end

	jot.print("E-warp: Cannot add more than ".. MAX_WARPS .. " warps")
end

-- swaps two slots, one of them can be free
local function swap_warp_slots(a, b)
	local first, second = warps[find_slot(a)], warps[find_slot(b)]
	if not (first or second) or math.min(a, b) < 1 or math.max(a, b) > MAX_WARPS then
		return jot.print("E-Warp: usage: warpSwap 1 3")
	end
	if first then first["slot"] = b end
	if second then second["slot"] = a end
	sort_warps()
	save_warps()
end

-- warps to the point in that slot
local function warp_to(slot)

	local index = find_slot(slot)
	if not index then
		jot.print("E-warp: There is no warp in that slot")
		return
	end
	local path = warps[index]["path"]	

	-- close all the current files -> optimization: don't close common files
	-- unsaved files stay open
	-- could add new opts flag to save on warp

	local all_bufs = jot.bufs()
	-- by number because two files can have the same name, from the last one so the numbers stay right
	for i = #all_bufs, 1, -1 do
		if not all_bufs[i]:changed() then
			jot.cmd(":bd " .. i)
		end
	end

	-- open all the files associated with the new warp point
	-- goes over a copy because missing files are removed from the list
	for _, file in ipairs({ table.unpack(warps[index]["files"]) }) do
		if not jot.file_exists(file) then
			remove_file_from_warp(warps[index]["path"], file)
		else
			jot.cmd(":e ".. file)
		end
	end

	jot.cmd(":cd ".. path)
	jot.print("Warped to ".. path)
	if opts.save_on_warp then
		save_warps()
	end
end

local function rename_warp(warp)
	local background = jot.window({ cols = 62, rows = 16, title = "Edit warp", footer = "R: remove file  Ctrl+Enter: save", footer_pos = "right" })
	local name = jot.window({ parent = background, x = 1, y = 1, cols = 60, title = "Name", input = warp.name, complete = "dir"}) -- add auto complete
	local path = jot.window({ parent = background, x = 1, y = 4, cols = 60, title = "Path", input = warp.path, complete = "dir" }) -- add auto complete
	local list = jot.window({ parent = background, x = 1, y = 7, cols = 60, rows = 8, title = "Files" })

	local file_list = {}
	for i, file in ipairs(warp["files"]) do
		file_list[i] = file
	end

	list:set(file_list)

	local at = 1
	local focused = name
	while true do
		at = math.max(1, math.min(at, #file_list))
		list:select(focused == list and at or nil)
		local ev = jot.wait(name, path, list)
		if ev.key or ev.text or ev.click then focused = ev.window end
		if ev.key == "escape" then break end
		if ev.window == list then
			if ev.key == "down" then at = at + 1 end
			if ev.key == "up" then at = at - 1 end
			if ev.wheel then at = at + (ev.wheel > 0 and 1 or -1) end
			if ev.click then
				list:focus()
				at = ev.line or at
			end
			if ev.key == "R" then
				table.remove(file_list, at)
				list:set(file_list)
			end
		end
		if ev.key == "tab" then
			if focused == name then
				focused = path
			elseif focused == path then
				focused = list
			else
				focused = name
			end
			focused:focus()
		end
		if ev.key == "ctrl+enter" then
			warp["name"] = name:text()
			warp["path"] = path:text()
			warp["files"] = file_list
			break
		end
	end
	background:close()
end

local function confirm_remove(name, path)

	local w = jot.window({ cols = 100, rows = 4, title = "Remove warp?", padding = { 0, 1 }, footer = "Enter: remove  Esc: cancel", footer_pos = "center", colors = { background = jot.color.background, border = "#ff5555", title = "#ff5555" }})
	w:put(1, "center", "You are about to delete this warp:")
	w:put(2, "center", name, "#ff5555")
	w:put(3, "center", "("..path..")", "#ff5555")
	local sure = false
	while true do
		local ev = jot.wait(w)
		if ev.key == "enter" then sure = true break end
		if ev.key == "esc" or ev.key == "escape" or ev.outside or ev.closed then break end
	end

	w:close()
	return sure
end

local function draw(w)
	local lines = {}
	for i, warp in ipairs(warps) do
		lines[i] = string.format("%2d  %s", warp["slot"], warp["name"])
	end
	w:set(lines)
	for i = 1, #warps do
		w:color(i, 1, 2, "keyword")
	end
end

local function draw_ui()
	local w = jot.window({ cols = 60, rows = 10, title = "Warps", title_pos = "left", padding = { 0, 1 }, footer = "Enter: warp  Alt+ ↑↓: swap r: rename  R: remove", footer_pos = "right" })
	draw(w)

	local at = 1
	while true do
		at = math.max(1, math.min(at, #warps)) -- the list can be shorter after a remove
		w:select(at)
		local warp = warps[at] -- nil when there are no warps
		local ev = jot.wait(w)
		if ev.key == "escape" or ev.outside then return end
		if ev.key == "alt+down" and warp and warp["slot"] < MAX_WARPS then
			swap_warp_slots(warp["slot"], warp["slot"] + 1)
			at = find_slot(warp["slot"])
			draw(w)
		end
		if ev.key == "alt+up" and warp and warp["slot"] > 1 then
			swap_warp_slots(warp["slot"], warp["slot"] - 1)
			at = find_slot(warp["slot"])
			draw(w)
		end
		if ev.key == "R" and warp then
			if confirm_remove(warp["name"], warp["path"]) then
				remove_warp_point(warp["slot"])
				draw(w)
			end
		end
		if ev.key == "r" and warp then
			rename_warp(warp)
			draw(w)
		end

		if ev.key == "down" then at = math.min(at + 1, #warps) end
		if ev.key == "up" then at = math.max(at - 1, 1) end
		if ev.wheel then
			if ev.wheel > 0 then
				at = math.min(at + 1, #warps)
			elseif ev.wheel < 0 then
				at = math.max(at - 1, 1)
			end
		end
		-- if ev.wheel then at = math.max(1, math.min(at + ev.wheel, #points)) end
		if ev.line then at = ev.line end
		if ev.key == "enter" or (ev.click and ev.line) then
			if warps[at] then return warp_to(warps[at]["slot"]) end
		end
	end
end

local function destroy_warps()
	warps = {}
	save_warps() --overrides the files stupid but works
end

-- Initialization
warps = serializer.deserialize(jot.read(config_file) or "")
if warps == nil then
	return
end

-- Registration
jot.command("warp", function(arg) 
	local a = arg:match("^(%d+)")
	warp_to(tonumber(a))
end)
jot.command("warpAdd", add_warp_point)
jot.command("warpAddCurrentFile", add_current_file_to_warp)
jot.command("warpAddAll", function()
	local bufs = jot.bufs()
	for _, buf in ipairs(bufs) do
		if buf.path then
			add_file_to_warp(buf.path)
		end
	end
	jot.print("Added ".. #bufs .. " files to warp")
end)
jot.command("warpShow", draw_ui)
jot.command("warpRemove", function(arg)
	remove_warp_point(tonumber(arg))
end)
jot.command("warpSwap", function(arg)
	local a, b = arg:match("^(%d+)%s+(%d+)$")
	swap_warp_slots(tonumber(a), tonumber(b))
end)
jot.command("warpReset", destroy_warps)

-- Events
-- only removes if cwd is a workspace
jot.on("close", function(buf)
	if opts.remove_file_on_close then
		local buf_name = buf:name()
		local path = jot.cwd()

		remove_file_from_warp(path, buf_name)
	end
end)
jot.on("quit", save_warps)
-- autosave loop
jot.on("enter", function()
	if autosave_started then
		return
	end
	autosave_started = true
	while running do
		jot.sleep(300) -- autosave every 5 min
		if not saving and dirty then
			save_warps()
			dirty = false
		end
	end
end)
