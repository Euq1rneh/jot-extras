-- Git for Jot: :git add, :git commit, :git status, :git diff, :git log
--
-- In settings.lua:       jot.plugin("git", { program = [[C:\path\to\git.exe]] })     (without program: the git on the PATH)
-- In keybindings.lua:    jot.map("ctrl+shift+g a", ":git add<CR>")
--                        jot.map("ctrl+shift+g c", ":git commit<CR>")
--                        jot.map("ctrl+shift+g s", ":git status<CR>")
-- Git works in Jot's working folder (:pwd shows it, :cd changes it).
local graph = require("graph")
local repo = require("utils")

local diff_colors = { ["+"] = "#50fa7b", ["-"] = "#ff5555", ["@"] = "#8be9fd" }

function darkenHex(hex, amount)
	amount = amount or 0.2

	local r = tonumber(hex:sub(2, 3), 16)
	local g = tonumber(hex:sub(4, 5), 16)
	local b = tonumber(hex:sub(6, 7), 16)

	r = math.floor(r * (1 - amount))
	g = math.floor(g * (1 - amount))
	b = math.floor(b * (1 - amount))

	return string.format("#%02X%02X%02X", r, g, b)
end


local opts = ...
local program = opts.program or "git" 
repo.setup(opts) -- setup the utils


local commit_window = nil
local bk_color = darkenHex(jot.color.background)

function commit(summary, description)
	local debug = string.format("Summary: %s | Description: %s", summary, description)
	jot.print(debug)
	
	local result = repo.commit(summary, description)
	if result ~= 0 then 
		jot.print("E-git: ".. result)
	end
end

function open_commit_window()
	local bk_color = darkenHex(jot.color.background)
	local commit_window = jot.window({ border = "rounded", padding = { 1, 2 }, colors = { background = bk_color, border = bk_color } })
	local commit_summary = jot.window({ parent = commit_window, title = "Commit Summary", title_pos = "left", input = "" })
	local commit_description = jot.window({ parent = commit_window, title = "Commit Description", title_pos = "left", input = "", multiline = true })
	local size = jot.size()

	commit_window:move({ cols = size.cols * 5 // 10, rows = math.max(size.rows * 4 // 10, 5) })
	-- the room inside it, with one cell on each side for the frames
	local cols, rows = commit_window.cols - 2, commit_window.rows
	commit_summary:move({ x = 1, y = 1, cols = cols })
	commit_description:move({ x = 1, y = 4, cols = cols, rows = math.max(rows - 5, 1) })
	
	while true do
		local ev = jot.wait(commit_summary, commit_description)
		if ev.key == "escape" then break end
		if ev.key == "tab" then
			(ev.window == commit_summary and commit_description or commit_summary):focus()
		end
		if ev.key == "ctrl+enter" then
			commit(commit_summary:text(), commit_description:text())
			break
		end
	end
	commit_window:close()
end

function populate_commits(commit_window)
	local commits = repo.get_commits()
	if commits == nil then 
		jot.print("E-git: Error while retrieving commit list")
		return
	end
	
	local rows, at = graph.rows(commits), 1
	graph.draw(commit_window, rows)
end

function populate_stage_unstage(w, files, message)
	if #files == 0 then
		w:set("")                                  -- clears what was there before
		w:put(1, "center", message, "comment")
		return
	end
	
	local lines = {}
	for i, file in ipairs(files) do 
		lines[i] = file.path
	end
	w:set(lines)
end

function refresh_files(stage, unstage)
	local staged, unstaged = repo.get_status() -- in case of error -> nil, error
	if not staged then 
		jot.print("E-git: " .. unstaged)
		return {}, {}
	end
	
	populate_stage_unstage(stage, staged, "Nothing staged")
	populate_stage_unstage(unstage, unstaged, "Nothing to stage")
	return staged, unstaged
end

function populate_diff(window, file, staged)
	if not file then
		window:set("")
		window:put(1, "center", "No file selected", "comment")
		return
	end
	local out, err = repo.get_diff(file, staged)
	if not out then return window:set("E-git: " .. err) end

	out = out:match("\n(@@.*)") or out         -- without Git's lines about the file
	local lines, colors = {}, {}
	for line in out:gmatch("([^\n]*)\n") do
		if #lines == 1000 then                 -- a huge diff would be slow
			lines[#lines + 1] = "..."
			break
		end
		lines[#lines + 1] = line
		colors[#lines] = diff_colors[line:sub(1, 1)]
	end
	window:set(lines)
	for i, color in pairs(colors) do window:color(i, 1, #lines[i], color) end
end

function build_window()
	local background = jot.window({title = "Git Panel", border = "rounded", padding = { 1, 2 }, colors = { background = bk_color, border = bk_color } })
	local stage = jot.window({ parent = background, title = "Staged", title_pos = "center" }) --add branch name in title
	local unstage = jot.window({ parent = background, title = "Unstaged", title_pos = "center" })
	local commits = jot.window({parent = background, title = "Commits for branch ".. repo.get_branch(), title_pos = "left"})
	local diff = jot.window({ parent = background, title = "Diff", title_pos = "center" })
	
	local size = jot.size()
	background:move({ cols = size.cols * 7 // 10, rows = math.max(size.rows * 8 // 10, 6) })
	-- the room inside it, with one cell on each side for the frames
	local cols, rows = background.cols - 2, background.rows - 2
	local wide = size.cols >= 80
	local gap = 1    -- empty columns between the results and the preview
	local left = wide and (cols - 2 - gap) // 2 or cols
	
	local h = math.max((rows - 4) // 3, 1)
	stage:move({ x = 1, y = 1, cols = left, rows = h })
	unstage:move({ x = 1, y = 1 + (h + 2), cols = left, rows = h })
	commits:move({ x = 1, y = 1 + 2 * (h + 2), cols = left, rows = math.max(rows - 2 * (h + 2), 1) })

	local windows = { background, stage, unstage, commits }
	if wide then
		diff:move({ x = left + 3 + gap, y = 1, cols = cols - left - 2 - gap, rows = rows })
		windows[#windows + 1] = diff
	else
		diff:close()
	end

	populate_commits(commits)
	local staged, unstaged = refresh_files(stage, unstage)
	local active, at = nil, 1
	local shown = nil                          -- what the diff shows now

	while true do
		local files = active == stage and staged or active == unstage and unstaged or {}
		at = math.max(math.min(at, #files), 1)
		stage:select()
		unstage:select()
		if files[at] then active:select(at) end

		local wanted = files[at] and (active == stage and "staged " or "unstaged ") .. files[at].path or ""
		if wide and shown ~= wanted then
			populate_diff(diff, files[at], active == stage)
			shown = wanted
		end

		local ev = jot.wait(table.unpack(windows))
		if ev.key == "escape" or ev.outside or ev.closed then return end

		if ev.key == "down" then at = at + 1 end
		if ev.key == "up" then at = at - 1 end
		if ev.key == "s" and #staged ~= 0 then active, at = stage, 1 end
		if ev.key == "u" and #unstaged ~= 0 then active, at = unstage, 1 end

		if ev.key == "c" then
			open_commit_window()
			populate_commits(commits)
			staged, unstaged = refresh_files(stage, unstage)
			shown = nil                        -- read the diff again
		end
		if ev.key == "enter" and files[at] then
			local move = active == stage and repo.unstage or repo.stage
			local result = move(files[at].path)
			if result.code ~= 0 then jot.print("E-git: " .. result.err) end
			staged, unstaged = refresh_files(stage, unstage)
			shown = nil
		end
		if ev.key == "P" then
			jot.print("Pushing...")
			local result = repo.push()
			jot.print(result == 0 and "Pushed" or "E-git: " .. result)
		end
	end
end

jot.command("git", build_window)

-- -- Runs Git out of sight and gives back what it said; Jot goes on meanwhile. If Git fails, the command bar shows why.
-- local function git(...)
-- 	local r = jot.run({ program, ... })
-- 	if r.code ~= 0 then
-- 		local said = (r.err .. " " .. r.out):gsub("%s+", " ")
-- 		error(said:find("%S") and said or "exit code " .. r.code, 0)
-- 	end
-- 	return r.out
-- end

-- -- Runs Git in the terminal panel. The panel uses PowerShell on Windows, which needs the & to run a quoted path.
-- local function terminal(args)
-- 	local quoted
-- 	if os.getenv("OS") == "Windows_NT" then
-- 		quoted = "& '" .. program:gsub("'", "''") .. "'"
-- 	else
-- 		quoted = "'" .. program:gsub("'", "'\\''") .. "'"
-- 	end
-- 	jot.cmd("!" .. quoted .. " --no-pager " .. args)
-- end

-- local actions = {}

-- function actions.add()
-- 	git("add", ".")
-- 	jot.print("git: all changes in this folder are staged")
-- end

-- function actions.commit()
-- 	local changes = "\n" .. git("status", "--porcelain")
-- 	if not changes:find("\n[^ ?]") then                 -- the first column is what is staged
-- 		error("nothing is staged yet, :git add does that", 0)
-- 	end
-- 	local message = jot.ask("Commit message: ")
-- 	if message and message:find("%S") then
-- 		jot.print(git("commit", "-m", message))
-- 	else
-- 		jot.print("git: no message, nothing committed")
-- 	end
-- end

-- function actions.status() terminal("status") end
-- function actions.diff() terminal("diff HEAD") end
-- function actions.log() terminal("log --oneline -50") end
-- function actions.push() terminal("push")end

-- jot.command("git", function(arg)
-- 	local action = actions[arg]
-- 	if not action then error("usage: :git add, commit, push, status, diff or log", 0) end
-- 	action()
-- end)
