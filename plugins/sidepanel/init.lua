-- the files below the working folder, as a tree beside the text
local w
local root = "."
local entries = {}       -- folder -> what is in it, only for folders that have been opened
local open = {}          -- folder -> true
local lines, at = {}, 1  -- what the panel shows: { path = , name = , depth = , folder = true or false }
local watching = {}      -- folder -> its jot.watch, for the folders that the panel shows
local coming = false     -- it is about to be filled again

local function is_open()
	return w and not w:closed()
end

-- the folders first, then the files
local function read(path)
	local names, err = jot.list(path)
	if not names then return { err = err } end
	local folders, files = {}, {}
	for _, name in ipairs(names) do
		if name:sub(-1) == "/" then
			folders[#folders + 1] = { path = path:gsub("/$", "") .. "/" .. name:sub(1, -2), name = name, folder = true }
		else
			files[#files + 1] = { path = path:gsub("/$", "") .. "/" .. name, name = name, folder = false }
		end
	end
	return table.move(files, 1, #files, #folders + 1, folders)
end

local show

-- Other programs have changed something in this folder. A git checkout changes many at once: those are shown together.
local function changed(path)
	entries[path] = nil
	if coming then return end
	coming = true
	jot.sleep(0.05)
	coming = false
	if is_open() then show() end
end

local function add(path, depth, seen)
	seen[path] = true
	watching[path] = watching[path] or jot.watch(path, changed)      -- before it is read, so nothing is missed
	entries[path] = entries[path] or read(path)
	for _, e in ipairs(entries[path]) do
		e.depth = depth
		lines[#lines + 1] = e
		if open[e.path] then add(e.path, depth + 1, seen) end
	end
end

-- all the folders that are not in `seen`
local function forget(seen)
	for path, watch in pairs(watching) do
		if not seen[path] then
			watch:stop()
			watching[path], entries[path] = nil, nil
		end
	end
end

-- fills the panel again; the same file or folder stays selected, or the line when it is gone
function show()
	local before, seen = lines[at] and lines[at].path, {}
	lines = {}
	add(root, 0, seen)
	forget(seen)
	at = math.max(1, math.min(at, #lines))
	local text = {}
	for i, e in ipairs(lines) do
		local mark = e.folder and (open[e.path] and "- " or "+ ") or "  "
		text[i] = ("  "):rep(e.depth) .. mark .. e.name:gsub("%c", "?")
		if e.path == before then at = i end
	end
	w:set(text)
	for i, e in ipairs(lines) do
		if e.folder then w:color(i, 1, #text[i], "keyword") end
	end
	w:select(at)
end

-- reads all the open folders again
local function refresh()
	entries = {}
	if is_open() then show() end
end

local function select(line)
	at = math.max(1, math.min(line, #lines))
	w:select(at)
end

local function toggle(e)
	open[e.path] = not open[e.path] or nil
	show()
	local now = entries[e.path]
	if now and now.err then jot.print(now.err) end
end

-- a folder opens or closes, a file goes to the text, and the keyboard with it
local function enter(e)
	if e.folder then return toggle(e) end
	local ok, err = pcall(jot.open, e.path)
	if not ok then jot.print(err) end
end

-- closes the folder, or goes to the one that this is in
local function left(e)
	if e.folder and open[e.path] then return toggle(e) end
	for i = at - 1, 1, -1 do
		if lines[i].depth < e.depth then return select(i) end
	end
end

local function select_path(path)
	for i, e in ipairs(lines) do
		if e.path == path and is_open() then return select(i) end
	end
end

-- jot.create, jot.rename or jot.delete, and what the panel shows after it
local function change(fn, ...)
	local ok, err = pcall(fn, ...)
	refresh()
	if not ok then jot.print("E: " .. err:gsub("^.-:%d+: ", "")) end
	return ok
end

-- in the folder that is selected, or the one that the selected file is in
local function create(e, what)
	local folder = not e and root or e.folder and e.path or e.path:match("^(.*)/")
	local name = jot.ask(("New %s in %s: "):format(what, folder == root and "." or folder:match("[^/]*$")))
	if not name or not name:find("%S") then return end
	if what == "folder" and not name:find("[/\\]$") then name = name .. "/" end
	local path = folder:gsub("/$", "") .. "/" .. name
	if e and e.folder then open[folder] = true end
	if change(jot.create, path) then select_path(path:gsub("/$", "")) end
end

local function rename(e)
	local old = e.name:gsub("/$", "")
	local name = jot.ask("Rename " .. old .. " to: ", old)
	if not name or not name:find("%S") or name == old then return end
	local path = e.path:match("^(.*/)") .. name:gsub("/$", "")
	if not change(jot.rename, e.path, path) then return end
	local now = {}                       -- the folders in it that were open stay open
	for p in pairs(open) do
		local inside = p == e.path or p:sub(1, #e.path + 1) == e.path .. "/"
		now[inside and path .. p:sub(#e.path + 1) or p] = true
	end
	open = now
	refresh()
	select_path(path)
end

local function delete(e)
	local what = e.folder and "the folder " .. e.name:gsub("/$", "") .. " and everything in it" or e.name
	local answer = (jot.ask("Delete " .. what .. "? (y/n) ") or ""):lower():match("^%s*(%a*)%s*$")
	if answer == "y" or answer == "yes" then change(jot.delete, e.path) end
end

local function open_panel()
	w = jot.window({ keep = true, side = "left", cols = 30, title = "Workspace" })
	local _ <close> = setmetatable({}, { __close = function() forget({}) end })      -- when this function ends, also by Shift+Esc
	refresh()
	w:focus()
	while true do
		local ev = jot.wait(w)
		if ev.closed then return end
		local click = ev.click and ev.line   -- nil below the last line
		if click then select(click) end
		local e = lines[at]                  -- nil in an empty folder
		if ev.key == "escape" then jot.cmd("mode edit")
		elseif ev.key == "r" then refresh()
		elseif ev.key == "%" then create(e, "file")
		elseif ev.key == "d" then create(e, "folder")
		elseif not e then                    -- the other keys need a line
		elseif ev.key == "R" then rename(e)
		elseif ev.key == "D" then delete(e)
		elseif ev.key == "down" then select(at + 1)
		elseif ev.key == "up" then select(at - 1)
		elseif ev.key == "pagedown" then select(at + w.rows)
		elseif ev.key == "pageup" then select(at - w.rows)
		elseif ev.key == "home" then select(1)
		elseif ev.key == "end" then select(#lines)
		elseif ev.key == "left" then left(e)
		elseif ev.key == "right" then
			if e.folder and not open[e.path] then toggle(e) end
		elseif ev.key == "enter" or click and ev.click == 1 then enter(e)
		end
	end
end

local function toggle_panel()
	if is_open() then w:close() else open_panel() end
end

local function panel_focus()
	if is_open() then w:focus() else open_panel() end
end

jot.on("dirchanged", function(new)
	root = new
	refresh()
end)

jot.command("sidepanel", toggle_panel)
jot.command("sp", toggle_panel)
jot.command("sidepanel_focus", panel_focus)
jot.command("sp_focus", panel_focus)
