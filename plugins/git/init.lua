-- Git for Jot: :git opens the panel
--
-- In settings.lua:       jot.plugin("git", { program = [[C:\path\to\git.exe]] })     (without program: the git on the PATH)
-- In keybindings.lua:    jot.map("ctrl+shift+g g", ":git<CR>")
-- In the panel 1, 2, 3 and 4 go to a window, and Tab to the next one.
-- Git works in Jot's working folder (:pwd shows it, :cd changes it).
local graph = require("graph")
local repo = require("utils")
local conflicts = require("conflicts")

local default_config = {program = "git"}
local opts = jot.merge(default_config, ...)

local red, green = "#ff5555", "#50fa7b"
local side_colors = { ours = "#50fa7b", theirs = "#8be9fd" }      -- the lines that only one version of a conflict has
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

repo.setup(opts)

local bk_color                                 -- a bit darker than the text. Set when the panel opens
local places = { "staged", "unstaged", "commits", "diff" }

-- The open panel, with all that its functions share:
--     background, win, right   its windows. right has the diff, or cover, ours, theirs and result while a conflict is solved
--     top, name                the folder of the repository, and its name
--     lists, at                what each window lists, and its selected line
--     active, from             the window that has the keys, and the list that the diff belongs to
--     wide                     there is room for the diff beside the lists. Else it covers them while it has the keys
--     shown                    what the diff shows now, nil to read it again
--     merging, undo            a merge is not finished yet, and what the files were before each choice in it
--     branch, their_name       the names of both versions in a merge
--     conflict, version        the file that is being solved, and the selected version: "ours" or "theirs"
--     outdated                 the server has new commits
local panel = nil

-- jot.wait, for the panel and what opens over it: the panel follows when Jot gets another size
function wait(...)
	local ev = jot.wait(...)
	if ev.size and panel and not panel.background:closed() then fit() end
	return ev
end

-- 1 file, 2 files
function count(n, word)
	return n .. " " .. word .. (n == 1 and "" or "s")
end

-- says how something went; result is 0 or what Git said
function report(result, done)
	jot.print(result == 0 and done or "E-git: " .. result)
end

-- FILLING THE WINDOWS

-- puts rows in a window; each is { text, color }, the color can be left out
function show_rows(window, rows)
	local lines = {}
	for i, row in ipairs(rows) do lines[i] = row[1]:gsub("\r", "") end
	window:set(lines)
	for i, row in ipairs(rows) do
		if row[2] then window:color(i, 1, nil, row[2]) end
	end
end

function show_message(window, text)
	window:set("")                             -- clears what was there before
	window:put(1, "center", text, "comment")
end

-- the commits of the branch, below those that are not pulled yet. Gives the rows; only those of a commit have a hash
function populate_commits()
	local commits = repo.get_commits()
	if commits == nil then 
		jot.print("E-git: Error while retrieving commit list")
		return {}
	end
	
	local rows = {}
	local function title(text)
		rows[#rows + 1] = { text = text, colors = { { 1, #text, "comment" } } }
	end
	local waiting = repo.get_unpulled()
	if #waiting > 0 then
		title("Not pulled yet (p: pull)")
		for _, commit in ipairs(waiting) do
			local text = commit.hash .. "  ↓ " .. commit.summary
			rows[#rows + 1] = { text = text, hash = commit.hash, colors = { { 1, #commit.hash, "keyword" }, { #commit.hash + 3, #commit.hash + 5, "#ffb86c" } } }
		end
		title("In " .. panel.branch)
	end
	for _, row in ipairs(graph.rows(commits)) do rows[#rows + 1] = row end
	graph.draw(panel.win.commits, rows)
	return rows
end

function populate_files(window, files, message)
	if #files == 0 then return show_message(window, message) end
	local rows = {}
	for i, file in ipairs(files) do
		rows[i] = file.kind == "U" and { "conflict: " .. file.path, red } or { file.path }
	end
	show_rows(window, rows)
end

function show_files()
	populate_files(panel.win.staged, panel.lists.staged, "Nothing staged")
	populate_files(panel.win.unstaged, panel.lists.unstaged, "Nothing to stage")
end

function refresh_files()
	local staged, unstaged = repo.get_status() -- in case of error -> nil, error
	if not staged then
		jot.print("E-git: " .. unstaged)
		staged, unstaged = {}, {}
	end

	-- the conflicts come first
	table.sort(unstaged, function(a, b)
		if (a.kind == "U") ~= (b.kind == "U") then return a.kind == "U" end
		return a.path < b.path
	end)
	panel.lists.staged, panel.lists.unstaged = staged, unstaged
	show_files()
end

-- the changes of a file. This and the next two give the rows that the diff shows
function populate_diff(file, staged)
	if not file then
		show_message(panel.right.diff, "No file selected")
		return {}
	end
	local out, err = repo.get_diff(file, staged)
	return show_diff(out and (out:match("\n(@@.*)") or out), err)      -- without Git's lines about the file
end

function populate_commit(hash)
	local out, err = repo.get_commit(hash)
	if not out then return show_diff(nil, err) end
	-- of Git's lines about each file only its name stays
	local lines, about_file = {}, false
	for line in out:gsub("\n\n+diff ", "\n\ndiff ", 1):gmatch("([^\n]*)\n") do
		if line:find("^diff %-%-git ") then
			about_file = true
			lines[#lines + 1] = "@@ " .. (line:match(" b/(.*)$") or line)
		elseif line:find("^@@") then
			about_file = false
			lines[#lines + 1] = "@@ ..."
		elseif not about_file or line:find("^Binary") or line:find("^rename") or line:find("^deleted file") or line:find("^new file") then
			lines[#lines + 1] = line
		end
	end
	return show_diff(table.concat(lines, "\n") .. "\n")
end

-- the text of a diff in its colors, or the error
function show_diff(out, err)
	local rows = {}
	for line in (out or "E-git: " .. err .. "\n"):gmatch("([^\n]*)\n") do
		if #rows == 1000 then                  -- a huge diff would be slow
			rows[#rows + 1] = { "..." }
			break
		end
		rows[#rows + 1] = { line, diff_colors[line:sub(1, 1)] }
	end
	show_rows(panel.right.diff, rows)
	return rows
end

-- the branch, and how many commits there are to push and to pull
function commits_title()
	local title = "[3] Commits for branch " .. panel.branch
	local ahead, behind = repo.get_ahead_behind()
	if ahead then title = title .. " ↑" .. ahead .. " ↓" .. behind end
	return title
end

-- WINDOWS OVER THE PANEL

-- shows rows until Enter, Esc or the key `extra`, and gives that key
function message_box(rows, title, footer, color, extra)
	local width = math.max(#title, #footer) + 2
	for _, row in ipairs(rows) do width = math.max(width, #row[1]) end
	local w = jot.window({ cols = width, rows = #rows, padding = { 1, 2 }, title = title, footer = footer, footer_size = "fit",
		colors = { background = bk_color, border = color, title = color } })
	show_rows(w, rows)
	w:focus()
	local key
	repeat
		local ev = wait(w)
		key = ev.key or (ev.outside or ev.closed) and "escape"
	until key == "enter" or key == "escape" or key and key == extra
	w:close()
	return key
end

function show_no_repository(err)
	local rows = { { "The working folder is not in a Git repository:" }, { "  " .. jot.cwd() }, { "" }, { ":cd goes to another folder" }, { ":!git init makes a new repository here" } }
	local title = "Not a Git repository"
	if not err:find("not a git repository", 1, true) then      -- something else, like a folder of another user: Git explains it
		title, rows = "Git cannot use this folder", {}
		for line in err:gmatch("[^\r\n]+") do rows[#rows + 1] = { line } end
	end
	message_box(rows, title, "Esc: close", red)
end

function commit(summary, description)
	jot.print(string.format("Summary: %s | Description: %s", summary, description))
	local result = repo.commit(summary, description)
	if result ~= 0 then jot.print("E-git: " .. result) end
end

function open_commit_window()
	local commit_window = jot.window({ cols = "55%", rows = "50%", border = "rounded", padding = { 1, 2 }, colors = { background = bk_color, border = bk_color } })
	local commit_summary = jot.window({ parent = commit_window, x = "0%", y = "0%", cols = "100%", title = "Commit Summary", title_pos = "left", input = "" })
	-- all of the room below the summary, which has 3 rows with its frame
	local commit_description = jot.window({ parent = commit_window, x = "0%", y = "0%", cols = "100%", rows = "100%", margin = { top = 3 }, title = "Commit Description", title_pos = "left", input = "", multiline = true })

	while true do
		local ev = wait(commit_summary, commit_description)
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

-- what a merge of this branch would do
function show_preview(window, branch)
	local info = repo.preview_merge(branch)
	local rows = {}
	if not info.conflicts then
		rows[1] = { "This Git cannot tell in advance if there are conflicts", "comment" }
	elseif #info.conflicts == 0 then
		rows[1] = { "No conflicts: Git can merge it by itself", green }
	else
		rows[1] = { "Conflicts in " .. count(#info.conflicts, "file") .. ", you will choose what to keep:", red }
		rows[2] = { "  " .. table.concat(info.conflicts, ", "), red }
	end
	rows[#rows + 1] = { "" }
	rows[#rows + 1] = { "It brings " .. count(info.count, "commit") .. ":" }
	for _, commit in ipairs(info.commits) do rows[#rows + 1] = { "  " .. commit } end
	if info.count > #info.commits then rows[#rows + 1] = { "  ..." } end
	window:move({ title = "What " .. branch .. " does to " .. panel.branch })
	show_rows(window, rows)
end

-- the branches to merge, and below them what the selected one brings. Gives its name, or nil
function pick_branch(branches)
	local into, rows = panel.branch, math.min(#branches, 8)
	local back = jot.window({ cols = 76, rows = rows + 13, title = "Which branch do you want to merge into " .. into .. "?",
		title_size = "fit", footer = "Up/Down: choose  Enter: merge it  Esc: cancel", footer_size = "fit", colors = { background = bk_color } })
	local list = jot.window({ parent = back, x = "0%", y = "0%", cols = "100%", rows = rows, title_size = "fit", title = "Branches with commits that " .. into .. " does not have" })
	local about = jot.window({ parent = back, x = "0%", y = "0%", cols = "100%", rows = "100%", margin = { top = rows + 2 } })
	list:set(branches)
	list:focus()                               -- keys pressed while Git looks at the branch are kept

	local at, shown, chosen = 1, nil, nil
	while not back:closed() do
		list:select(at)
		if shown ~= at then show_preview(about, branches[at]) end
		shown = at
		local ev = wait(list, back)
		local clicked = ev.click and ev.window == list and ev.line
		if ev.key == "down" then at = math.min(at + 1, #branches) end
		if ev.key == "up" then at = math.max(at - 1, 1) end
		if clicked then at = clicked end
		if ev.key == "enter" or clicked and ev.click == 2 then chosen = branches[at] end
		if chosen or ev.key == "escape" or ev.outside then back:close() end
	end
	return chosen
end

-- Git does not know about text that is not saved yet, so ask before it changes files
function unsaved_is_ok()
	for _, buf in ipairs(jot.bufs()) do
		if buf.path and buf:changed() then
			return jot.ask(buf:name() .. " is not saved. Go on? (y/n) ") == "y"
		end
	end
	return true
end

-- loads open files again that Git has changed
function reload_buffers()
	local current = jot.buf()
	for _, buf in ipairs(jot.bufs()) do
		local text = buf.path and not buf:changed() and jot.read(buf.path)
		if text and text:gsub("\r\n", "\n") ~= buf:text() then
			buf:switch()
			jot.cmd("e")
		end
	end
	current:switch()
end

-- CONFLICTS

-- reads a file with a conflict. Its kind is
--     marks    it has conflicts that Git has marked
--     whole    one side has deleted it, or it is not a text: you can only keep one side's file
--     solved   you have edited it, and no marks are left
--     broken   some of the marks are gone, so nobody can tell what belongs where
local function read_conflict(path)
	local c = { path = path, text = jot.read(panel.top .. "/" .. path), at = 1, top = 0, list = {} }
	if c.text then c.lines, c.list = conflicts.find(c.text) end
	if #c.list > 0 then
		c.kind = "marks"
		return c
	end
	c.ours, c.theirs = repo.get_version(path, "ours"), repo.get_version(path, "theirs")
	if c.text and c.ours and c.theirs and c.text:gsub("\r\n", "\n") ~= c.ours:gsub("\r\n", "\n") then
		local text = "\n" .. c.text
		c.kind = (text:find("\n<<<<<<< ") or text:find("\n>>>>>>> ")) and "broken" or "solved"
	else
		c.kind = "whole"
	end
	return c
end

function add_rows(rows, lines, color)
	for _, line in ipairs(lines) do rows[#rows + 1] = { line, color } end
end

-- These three fill view, the rows of ours, theirs and result, for each kind of conflict
function view_marks(c, view)
	local one, only = c.list[c.at], {}
	only.ours, only.theirs = conflicts.compare(one.ours, one.theirs)
	local before, after = conflicts.around(c.lines, c.list, c.at, 3, 3)
	for side, color in pairs(side_colors) do
		local rows = view[side]
		add_rows(rows, before, "comment")
		if #one[side] == 0 then add_rows(rows, { "(nothing here)" }, color) end
		for i, line in ipairs(one[side]) do rows[#rows + 1] = { line, only[side][i] and color } end
		add_rows(rows, after, "comment")
	end

	local kept = one[panel.version]
	local room = math.max(panel.right.result.rows - #kept, 2)
	before, after = conflicts.around(c.lines, c.list, c.at, room // 2, room)
	add_rows(view.result, before, "comment")
	add_rows(view.result, kept, side_colors[panel.version])
	add_rows(view.result, after, "comment")
end

function view_whole(c, view)
	for side, color in pairs(side_colors) do
		local text = c[side]
		if not text then
			view[side] = { { "(the file is deleted)", color } }
		elseif text:find("\0") then
			view[side] = { { "(not a text)", color } }
		else
			for line in (text:gsub("\n$", "") .. "\n"):gmatch("(.-)\n") do table.insert(view[side], { line }) end
		end
	end
	view.result = { { c[panel.version] and "The file will be this version." or "The file will be deleted.", side_colors[panel.version] } }
end

function view_by_hand(c, view)
	local solved = c.kind == "solved"
	view.ours = { { solved and "You have solved this file by hand, no conflicts are left." or "Some of the marks of Git are missing in this file." } }
	view.result = { { solved and "Enter: the file is ready" or "e: open the file, and solve it by hand" } }
end

function show_conflict()
	local c, right = panel.conflict, panel.right
	local view = { ours = {}, theirs = {}, result = {} }
	local by_hand = c.kind ~= "marks" and c.kind ~= "whole"
	local fill = by_hand and view_by_hand or c.kind == "marks" and view_marks or view_whole
	fill(c, view)

	-- c.top is how far all of them are scrolled
	local longest = 0
	for name, rows in pairs(view) do longest = math.max(longest, #rows - right[name].rows) end
	c.top = math.max(math.min(c.top, longest), 0)
	for name, rows in pairs(view) do
		local height = right[name].rows
		local from = math.max(math.min(c.top, #rows - height), 0)
		show_rows(right[name], table.move(rows, from + 1, from + height, 1, {}))
	end
	right.ours:move({ title = "Yours (" .. panel.branch .. ")" })
	right.theirs:move({ title = "Theirs (" .. panel.their_name .. ")" })
	right.result:move({ title = by_hand and "" or "Result with " .. (panel.version == "ours" and "yours" or "theirs") })
end

function select_version(version)
	panel.version = version
	show_conflict()
end

function scroll_conflict(by)
	panel.conflict.top = panel.conflict.top + by
	show_conflict()
end

-- goes to another conflict of the file
function step_conflict(by)
	local c = panel.conflict
	local to = c.kind == "marks" and c.at + by
	if not to or not c.list[to] then return end
	c.at, c.top = to, 0
	select_version("ours")
end

function edit_conflict()
	local c = panel.conflict
	if not c.text then return jot.print("This file is not a text, or it is deleted") end
	panel.background:close()
	jot.open(panel.top .. "/" .. c.path, c.kind == "marks" and c.list[c.at].from or 1)
end

-- the last choice of a file: tells Git that it is solved. Gives 0 or an error
function finish_file(c, keep)
	if c.kind == "whole" then
		if not c[keep] then return repo.delete(c.path) end
		local result = c.ours and c.theirs and repo.take_version(c.path, keep) or 0
		if result ~= 0 then return result end
	end
	return repo.stage(c.path)
end

-- keep is "ours", "theirs" or "both"
function solve(keep)
	local c = panel.conflict
	local file = panel.top .. "/" .. c.path
	if c.kind == "broken" then return jot.print("Edit " .. c.path .. " and save it, then come back") end
	if c.kind == "whole" and keep == "both" then return jot.print("Only one of these can be kept") end
	if c.kind == "marks" and jot.read(file) ~= c.text then
		panel.shown = nil                      -- somebody has changed the file since it was read
		return jot.print(c.path .. " has changed, look again")
	end

	local last = #c.list <= 1
	table.insert(panel.undo, { path = c.path, text = c.text, staged = last })
	if c.kind == "marks" then jot.write(file, conflicts.solve(c.lines, c.list[c.at], keep)) end
	if not last then
		reload_buffers()
		panel.conflict = read_conflict(c.path)
		panel.conflict.at = math.min(c.at, #panel.conflict.list)
		return select_version("ours")
	end

	local result = finish_file(c, keep)
	reload_buffers()
	refresh()
	if result ~= 0 then return jot.print("E-git: " .. result) end
	if count_conflicts() > 0 then
		go_to_conflict()
		return jot.print(c.path .. " is solved")
	end
	go_to("unstaged")
	draw()                                     -- so the question is not beside a conflict that is solved
	finish_merge()
end

function undo_choice()
	if not panel.merging then return end
	local last = table.remove(panel.undo)
	if not last then return jot.print("Nothing to undo") end
	local result = last.staged and repo.unresolve(last.path) or 0
	if last.text then jot.write(panel.top .. "/" .. last.path, last.text) end
	reload_buffers()
	refresh()
	go_to_conflict(last.path)
	if result ~= 0 then jot.print("E-git: " .. result) end
end

-- DRAWING THE PANEL

-- the diff is beside the lists, with an empty column between, or over them. All the rest is in percent, and follows Jot by itself
function place()
	local wide, diff = jot.size().cols >= 80, panel.right.diff
	local cols = wide and "50%" or "100%"
	panel.wide = wide
	for _, w in pairs(panel.win) do w:move({ cols = cols }) end
	if diff then diff:move({ x = wide and "50%" or "0%", cols = cols, margin = { left = wide and 1 or 0 } }) end
end

-- what is on the right: "diff", "conflict", which takes the whole panel and makes it larger, or nil
function set_right(kind)
	local back, was_large = panel.background, panel.right.cover
	for _, w in pairs(panel.right) do w:close() end
	panel.right = {}
	if kind == "conflict" then
		back:move({ cols = "95%", rows = "95%" })
		panel.right = {
			cover = jot.window({ parent = back, x = "0%", y = "0%", cols = "100%", rows = "100%", border = "none", colors = { background = bk_color } }),
			ours = jot.window({ parent = back, x = "0%", y = "0%", cols = "50%", rows = "60%" }),
			theirs = jot.window({ parent = back, x = "50%", y = "0%", cols = "50%", rows = "60%", margin = { left = 1 } }),
			result = jot.window({ parent = back, x = "0%", y = "60%", cols = "100%", rows = "40%" }),
		}
		return
	end
	back:move({ cols = "75%", rows = "90%" })
	if was_large then show_files() end         -- their messages are in the middle
	if kind == "diff" then
		panel.right.diff = jot.window({ parent = back, y = "0%", rows = "100%", title = "[4] Diff", title_pos = "center" })
		place()
	end
end

-- the diff of the selected file or commit, or its conflicts
function show_right(row)
	local from = panel.from
	local solving = panel.active == "diff" and row and row.kind == "U"
	local wanted = not row and "" or row.hash or (solving and "solve " or from .. " ") .. row.kind .. " " .. row.path
	if panel.shown == wanted then return end

	panel.shown, panel.at.diff, panel.version = wanted, 1, "ours"
	panel.conflict = solving and read_conflict(row.path) or nil
	set_right(solving and "conflict" or "diff")
	if solving then
		local deleted = panel.conflict.kind == "whole" and not panel.conflict.ours
		select_version(deleted and "theirs" or "ours")
	else
		panel.lists.diff = from == "commits" and row and populate_commit(row.hash) or populate_diff(row, from == "staged")
	end
end

function conflicts_text(n)
	return n == 1 and "1 file has conflicts" or n .. " files have conflicts"
end

function set_title()
	local n, c = count_conflicts(), panel.conflict
	local title = "Git Panel: " .. (panel.name or "?")
	if c then
		title = c.path
		if c.kind == "marks" then title = title .. ", line " .. c.list[c.at].from .. ", conflict " .. c.at .. " of " .. #c.list end
		if n > 1 then title = title .. ", " .. n .. " files to solve" end
	elseif n > 0 then
		title = title .. ", MERGING: " .. conflicts_text(n)
	elseif panel.merging then
		title = title .. ", MERGING: all conflicts are solved (c: finish)"
	elseif panel.outdated then
		title = title .. ", the server has new commits (f: fetch)"
	end
	panel.background:move({ title = title, colors = { title = panel.merging and not c and red or "default" } })
end

-- the keys that work now, for the lower line
function key_help()
	local c, active = panel.conflict, panel.active
	if c and c.kind == "marks" then return "Left/Right: yours or theirs  Enter: keep it  b: keep both  e: edit by hand  Up/Down: other conflict  u: undo  Tab: lists" end
	if c and c.kind == "whole" then return "Left/Right: yours or theirs  Enter: keep it  u: undo  Tab: lists" end
	if c and c.kind == "solved" then return "Enter: it is solved  e: edit by hand  u: undo  Tab: lists" end
	if c then return "e: edit by hand  Tab: lists" end
	if panel.merging then return "Tab: window  Enter: solve  c: finish the merge  A: cancel the merge" end
	local enter = active == "staged" and "  Enter: unstage" or active == "unstaged" and "  Enter: stage" or ""
	return "Tab: window" .. enter .. "  c: commit  m: merge  f: fetch  p: pull  P: push"
end

-- the colored frames, and the selected line of each window
function mark_windows(row)
	local active, at, right = panel.active, panel.at, panel.right
	for name, w in pairs(panel.win) do
		local marked = panel.lists[name][at[name]] and (name == active or name == panel.from)      -- what the diff shows stays marked
		w:select(marked and at[name] or nil)
		w:move({ colors = { border = name == active and "keyword" or "default" } })
	end
	if right.diff then
		right.diff:select(active == "diff" and row and at.diff or nil)
		right.diff:move({ colors = { border = active == "diff" and "keyword" or "default" } })
	elseif right.result then
		local color = side_colors[panel.version]
		right.ours:move({ colors = { border = panel.version == "ours" and color or "default" } })
		right.theirs:move({ colors = { border = panel.version == "theirs" and color or "default" } })
		right.result:move({ colors = { border = color } })
	end
end

-- draws what may have changed since the last key
function draw()
	local from, at = panel.from, panel.at
	local list = panel.lists[from]
	at[from] = math.max(math.min(at[from], #list), 1)
	while from == "commits" and list[at.commits] and not list[at.commits].hash do at.commits = at.commits + 1 end      -- a title
	local row = list[at[from]]

	if panel.wide or panel.active == "diff" then
		show_right(row)
	else
		set_right()
		panel.shown, panel.conflict = nil, nil
	end
	set_title()
	mark_windows(row)
	panel.background:move({ footer = key_help() })
end

-- Jot has another size
function fit()
	place()
	if panel.right.result then show_conflict() end
	show_files()                               -- their messages are in the middle
	if panel.shown == "" then panel.shown = nil end
	draw()
end

-- reads everything again
function refresh()
	panel.background:focus()                   -- keys pressed meanwhile are kept, also after another window has closed
	panel.merging = repo.is_merging()
	panel.branch = repo.get_branch() or "?"
	if panel.merging then
		-- "Merge branch 'x'", or "Merge branch 'main' of <server>" after a pull
		local message = repo.get_merge_message()
		panel.their_name = message:find("' of ") and "the server" or message:match("'(.-)'") or "the other one"
	end
	panel.win.commits:move({ title = commits_title() })
	panel.lists.commits = populate_commits()
	refresh_files()
	panel.shown = nil                          -- read the diff again
end

-- GOING AROUND

function go_to(name)
	panel.active = name
	if name ~= "diff" then panel.from = name end
end

function next_window(by)
	for i, name in ipairs(places) do
		if name == panel.active then return go_to(places[(i - 1 + by) % #places + 1]) end
	end
end

-- selects a file in one of the lists. Gives false when it is not there
function select_file(name, path)
	for i, file in ipairs(panel.lists[name]) do
		if file.path == path then
			go_to(name)
			panel.at[name] = i
			return true
		end
	end
	return false
end

-- without a path it is the first one
function go_to_conflict(path)
	go_to("unstaged")
	panel.at.unstaged = 1                      -- the conflicts are the first ones
	if path then select_file("unstaged", path) end
	panel.active, panel.shown = "diff", nil
end

function step(by)
	local name = panel.active
	local list, to = panel.lists[name] or {}, panel.at[name] + by
	while name == "commits" and list[to] and not list[to].hash do to = to + by end      -- lines without a commit
	if list[to] then panel.at[name] = to end
end

function click(ev)
	for name, w in pairs(panel.win) do
		if ev.window == w then
			local row = ev.line and panel.lists[name][ev.line]
			go_to(name)
			if row and (name ~= "commits" or row.hash) then panel.at[name] = ev.line end
		end
	end
	for name, w in pairs(panel.right) do
		if ev.window == w then
			panel.active = "diff"
			if side_colors[name] then select_version(name) end
		end
	end
end

-- WHAT THE KEYS DO

function count_conflicts()
	local n = 0
	for _, file in ipairs(panel.lists.unstaged) do
		if file.kind == "U" then n = n + 1 end
	end
	return n
end

-- one line of the warning
function describe_conflict(path)
	local c = read_conflict(path)
	local what = c.kind == "marks" and ": " .. count(#c.list, "conflict")
		or c.kind == "solved" and ": solved by hand"
		or c.kind == "whole" and not c.ours and ": you deleted it"
		or c.kind == "whole" and not c.theirs and ": they deleted it" or ""
	return "  " .. path .. what
end

-- says that a merge has stopped, and does what is chosen then
function warn()
	local n = count_conflicts()
	local rows = { { panel.branch .. " and " .. panel.their_name .. " have changed the same places." }, { "Git cannot know which version is right:" } }
	for i = 1, math.min(n, 10) do rows[#rows + 1] = { describe_conflict(panel.lists.unstaged[i].path), red } end
	if n > 10 then rows[#rows + 1] = { "  and " .. n - 10 .. " more", red } end
	rows[#rows + 1] = { "" }
	rows[#rows + 1] = { "Nothing is committed until you have chosen what to keep." }

	local key = message_box(rows, "Conflicts in " .. count(n, "file"), "Enter: solve them now  Esc: later  A: cancel the merge", red, "A")
	panel.background:focus()
	if key == "enter" then go_to_conflict() end
	if key == "A" then cancel_merge() end
end

function finish_merge()
	if count_conflicts() > 0 then
		go_to_conflict()
		return jot.print("Solve the conflicts first")
	end
	local key = message_box({ { repo.get_merge_message() } }, "Finish merge?", "Enter: yes  Esc: later", "default")
	panel.background:focus()
	if key ~= "enter" then return jot.print("Not finished yet: c finishes the merge, u goes back to the last conflict") end
	local result = repo.finish_merge()
	if result == 0 then panel.undo = {} end
	refresh()
	report(result, "Merged")
end

-- a pull or a merge, or the end of one; the message tells how it went
function bring_in(action, done, ...)
	local result, in_the_way = action(...)
	panel.undo = {}
	reload_buffers()
	if result == 0 and action == repo.pull then panel.outdated = false end
	refresh()
	local n = count_conflicts()
	if n > 0 then
		jot.print(conflicts_text(n))
		panel.at.unstaged = 1
		go_to("unstaged")
		draw()                                 -- the lists behind the warning
		return warn()
	end
	if result == 0 or #in_the_way == 0 then return report(result, done) end

	-- Git would have to write over files with changes that are in no commit
	local path = in_the_way[1]
	if not select_file("unstaged", path) then select_file("staged", path) end
	local more = #in_the_way > 1 and " and " .. #in_the_way - 1 .. " more" or ""
	jot.print("Stopped, nothing was changed. First commit " .. path .. more .. " (Enter: stage, c: commit), then try again")
end

function cancel_merge()
	if not panel.merging then return end
	if jot.ask("Cancel the merge? What you solved is lost (y/n) ") == "y" then bring_in(repo.abort_merge, "Merge cancelled") end
end

-- is a merge in the way of another one?
function is_busy()
	if panel.merging then jot.print("Finish this merge first: c finishes it, A cancels it") end
	return panel.merging
end

function pull()
	if is_busy() or not unsaved_is_ok() then return end
	jot.print("Pulling...")
	bring_in(repo.pull, "Pulled")
end

function merge()
	if is_busy() then return end
	local branches, err = repo.get_unmerged_branches()
	if not branches then return jot.print("E-git: " .. err) end
	if #branches == 0 then return jot.print("Every branch is merged already") end
	local name = pick_branch(branches)
	panel.background:focus()
	if name and unsaved_is_ok() then bring_in(repo.merge, "Merged " .. name, name) end
end

function push()
	jot.print("Pushing...")
	local result = repo.push()
	refresh()
	report(result, "Pushed")
end

function fetch()
	jot.print("Fetching...")
	local result = repo.fetch()
	if result == 0 then panel.outdated = false end
	refresh()
	report(result, "Fetched")
end

function commit_or_finish()
	if panel.merging then return finish_merge() end
	open_commit_window()
	refresh()
end

-- Enter in a list: stages the file, takes it out again, or solves it
function toggle_file()
	local name = panel.active
	local file = (name == "staged" or name == "unstaged") and panel.lists[name][panel.at[name]]
	if not file then return end
	if file.kind == "U" then return go_to_conflict(file.path) end
	if panel.merging and name == "staged" then
		-- the merge would lose this file, and it would stay behind when the merge is cancelled
		return jot.print("This file belongs to the merge. u undoes your last choice, A cancels the merge")
	end
	local result = (name == "staged" and repo.unstage or repo.stage)(file.path)
	if result ~= 0 then jot.print("E-git: " .. result) end
	refresh_files()
	panel.shown = nil
end

local keys = {
	["1"] = function() go_to("staged") end,
	["2"] = function() go_to("unstaged") end,
	["3"] = function() go_to("commits") end,
	["4"] = function() go_to("diff") end,
	["tab"] = function() next_window(1) end,
	["shift+tab"] = function() next_window(-1) end,
	["down"] = function() step(1) end,
	["up"] = function() step(-1) end,
	["escape"] = function() panel.background:close() end,
	["enter"] = toggle_file,
	["c"] = commit_or_finish,
	["f"] = fetch,
	["p"] = pull,
	["P"] = push,
	["m"] = merge,
	["u"] = undo_choice,
	["A"] = cancel_merge,
}

-- these come first while a conflict is open
local conflict_keys = {
	["left"] = function() select_version("ours") end,
	["right"] = function() select_version("theirs") end,
	["down"] = function() step_conflict(1) end,
	["up"] = function() step_conflict(-1) end,
	["pagedown"] = function() scroll_conflict(panel.right.ours.rows // 2) end,
	["pageup"] = function() scroll_conflict(-(panel.right.ours.rows // 2)) end,
	["enter"] = function() solve(panel.version) end,
	["b"] = function() if panel.conflict.kind ~= "solved" then solve("both") end end,
	["e"] = edit_conflict,
}

-- `first` is the window that gets the keys: one of places
function open_panel(first)
	bk_color = darkenHex(jot.color.background)
	local top, err = repo.get_top()
	if not top then return show_no_repository(err) end
	local back = jot.window({ cols = "75%", rows = "90%", title_size = "fit", footer_size = "fit", border = "rounded", padding = { 1, 2 }, colors = { background = bk_color } })
	panel = {
		top = top, name = top:match("[^/]+$"), background = back, right = {}, undo = {}, version = "ours",
		win = {
			staged = jot.window({ parent = back, x = "0%", y = "0%", rows = "33.4%", title = "[1] Staged", title_pos = "center" }),
			unstaged = jot.window({ parent = back, x = "0%", y = "33.4%", rows = "33.3%", title = "[2] Unstaged", title_pos = "center" }),
			commits = jot.window({ parent = back, x = "0%", y = "66.7%", rows = "33.3%", title_size = "fit", title_pos = "left" }),
		},
		lists = { staged = {}, unstaged = {}, commits = {} },
		at = { staged = 1, unstaged = 1, commits = 1, diff = 1 },
	}
	go_to("unstaged")
	go_to(first or "unstaged")
	place()
	refresh()
	jot.cmd("git check")                       -- goes on beside this
	if count_conflicts() > 0 and not first then
		draw()
		warn()
	end
	run_panel()
end

function run_panel()
	while not panel.background:closed() do
		draw()
		local windows = { panel.background }
		for _, w in pairs(panel.win) do windows[#windows + 1] = w end
		for _, w in pairs(panel.right) do windows[#windows + 1] = w end
		local ev = wait(table.unpack(windows))
		local action = panel.conflict and conflict_keys[ev.key] or keys[ev.key]
		if ev.outside or ev.closed then
			panel.background:close()
		elseif ev.click then
			click(ev)
		elseif ev.wheel and panel.conflict then
			scroll_conflict(ev.wheel)
		elseif action then
			action()
		end
	end
end

-- Looks if the server has something new, beside the panel, which can be used meanwhile
function check_server()
	local mine = panel
	local outdated = repo.is_outdated()
	if mine and mine == panel and not mine.background:closed() then
		mine.outdated = outdated
		set_title()
	end
end

jot.command("git", function(arg)
	if arg == "check" then return check_server() end
	if arg == "" then return open_panel() end
	for _, name in ipairs(places) do
		if arg == name then return open_panel(name) end
	end
	jot.print("usage: :git, or :git staged, unstaged, commits or diff")
end, { complete = places })
