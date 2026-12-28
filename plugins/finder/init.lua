-- :find opens a file of the project by a part of its name. It looks like Telescope for Neovim: the prompt is at the
-- bottom, with the best match right above it, and the preview is on the right. :find grep finds text in the files,
-- and :find file_grep in the file that is open.
--
-- In keybindings.lua:  jot.map("ctrl+p", ":find<CR>")
-- In settings.lua, to see hidden files and those in .gitignore too:  jot.plugin("finder", { hidden = true, ignored = true })
--
-- Another plugin can let you pick from a list of its own, in a command:
--     local item = require("finder").pick("Branches", jot.lines({ "main", "test" }))
-- For a list of files without the preview:  pick("Themes", list, typed, { preview = false })

local default_opts = {hidden = false, ignored = false}
local opts = jot.merge(default_opts, ...)

local M = {}

-- One result, with ">" in front of the selected one. A text that is too long loses its start, because a path ends with
-- the name of the file. A line of jot.grep starts with the path and loses its end, and so does a line of a buffer, which has
-- its number in front.
local function show(window, line, item, cols, selected)
	local prefix = selected and "> " or "  "
	if item.line and not item.col then
		prefix = prefix .. ("%5d │ "):format(item.line)
		local _, tabs = item.text:gsub("\t", "")
		cols = cols - tabs * (jot.opt.tabstop - 1)      -- a tab takes more than one column
	end
	local text, cut, last = item.text, 0, #item.text
	local len = utf8.len(text) or #text
	cols = cols - utf8.len(prefix)
	if len > cols and cols > 1 and item.line then
		last = utf8.offset(text, cols) - 1
		text = text:sub(1, last) .. "…"
	elseif len > cols and cols > 1 then
		cut = (utf8.offset(text, len - cols + 2) or 1) - 1
		text = "…" .. text:sub(cut + 1)
		cut = cut - #"…"
	end
	window:put(line, 1, prefix .. text)
	if selected then window:color(line, 1, 1, "keyword") end
	if #prefix > 2 then window:color(line, 3, #prefix, "comment") end
	cut = cut - #prefix
	for _, m in ipairs(item.matches) do
		-- what is cut off, and the "…" itself, has no color
		local from = math.max(m[1] - cut, #prefix + 1)
		local to = math.min(m[2], last) - cut
		if to >= from then window:color(line, from, to, "keyword") end
	end
end

local function darkenHex(hex, amount)
	amount = amount or 0.2

	local r = tonumber(hex:sub(2, 3), 16)
	local g = tonumber(hex:sub(4, 5), 16)
	local b = tonumber(hex:sub(6, 7), 16)

	r = math.floor(r * (1 - amount))
	g = math.floor(g * (1 - amount))
	b = math.floor(b * (1 - amount))

	return string.format("#%02X%02X%02X", r, g, b)
end

-- The results above the prompt and the preview beside them, or no preview when Jot is narrow or `preview` is false.
local function layout(w, preview)
	local size = jot.size()
	w.background:move({ cols = size.cols * 7 // 10, rows = math.max(size.rows * 8 // 10, 6) })
	-- the room inside it, with one cell on each side for the frames
	local cols, rows = w.background.cols - 2, w.background.rows - 2
	local wide = preview and size.cols >= 80
	local gap = 1    -- empty columns between the results and the preview
	local left = wide and (cols - 2 - gap) // 2 or cols
	w.names:move({ x = 1, y = 1, cols = left, rows = math.max(rows - 3, 1) })
	w.prompt:move({ x = 1, y = rows, cols = left })
	if not wide then
		if w.preview then w.preview:close() end
		w.preview = nil
		return
	end
	w.preview = w.preview or jot.window({ parent = w.background, title = "File Preview", title_pos = "center" })
	w.preview:move({ x = left + 3 + gap, y = 1, cols = cols - left - 2 - gap, rows = rows })
end

local function open_windows(title, typed)
	local bk_color = darkenHex(jot.color.background)
	local background = jot.window({ border = "rounded", padding = { 1, 2 }, colors = { background = bk_color, border = bk_color } })
	local names = jot.window({ parent = background, title = "Results", title_pos = "center" })
	local prompt = jot.window({ parent = background, rows = 1, title = title, title_pos = "center" })
	-- between the "> " of the prompt and its count
	local input = jot.window({ parent = prompt, x = 2, y = 0, input = typed or "", border = "none" })
	return { background = background, names = names, prompt = prompt, input = input }
end

-- Fills the windows. The best item is in the last row.
local function draw(w, count, items, item)
	w.prompt:set("")
	w.prompt:put(1, 1, ">", "keyword")
	w.prompt:put(1, "right", count, "comment")
	w.input:move({ cols = math.max(w.prompt.cols - 3 - #count, 1) })

	local cols, rows = w.names.cols, w.names.rows
	w.names:set("")
	w.names:select(nil)
	for i, it in ipairs(items) do
		show(w.names, rows - i + 1, it, cols, it == item)
		if it == item then w.names:select(rows - i + 1) end
	end
	if not w.preview then return end
	if not item then w.preview:set("")
	elseif w.buf then w.preview:buf(w.buf, item.line)
	else w.preview:file(item.path, item.line) end
end

-- Lets you choose from `list` (jot.files, jot.grep or jot.lines). Gives the item, or nil after Esc.
-- With { preview = false } as `look` there is no preview. With { buf = buf } the list has the lines of that buffer, and the
-- preview shows it.
function M.pick(title, list, typed, look)
	local buf = look and look.buf
	local preview = (list.files or buf) and not (look and look.preview == false)
	local w = open_windows(title, typed)
	w.buf = buf
	local at, top, opening = 1, 1, false
	layout(w, preview)
	list:query(w.input:text())
	while true do
		local found, total = list:count()
		local rows = w.names.rows
		at = math.max(1, math.min(at, found))
		top = math.max(at - rows + 1, math.min(top, at), 1)
		local items = list:items(top, top + rows - 1)
		if buf then for _, it in ipairs(items) do it.line = it.n end end
		local item = items[at - top + 1]
		draw(w, found .. " / " .. total .. (list:done() and "" or " ..."), items, item)

		-- Enter counts for what is typed, so it waits until the list is that far
		if opening and list:ready() then
			if item then return item end
			opening = false
		end

		local ev = jot.wait(w.input, w.names, list)
		if ev.key == "escape" or ev.outside then return nil end
		if ev.key == "enter" then opening = true end
		if ev.key == "up" or ev.key == "ctrl+p" then at = at + 1 end
		if ev.key == "down" or ev.key == "ctrl+n" then at = at - 1 end
		if ev.key == "pageup" then at = at + rows end
		if ev.key == "pagedown" then at = at - rows end
		if ev.wheel then 
			if ev.wheel < 0 then 
				at = at + 1
			else 
				at = at - 1
			end
		end
		if ev.click and ev.line and items[rows - ev.line + 1] then return items[rows - ev.line + 1] end
		if ev.size then layout(w, preview) end
		if ev.text then
			list:query(ev.text)
			at = 1
		end
	end
end

-- What comes after :find, with a function(typed, opts) for each. To add one, put it in a file next to this one, as in
-- grep.lua, and name it here.
local parts = {
	grep = require("grep"),
	themes = require("theme"),
	file_grep = require("file_grep"),
	files = function(typed)
		local file = M.pick("Find Files", jot.files({ hidden = opts.hidden, ignored = opts.ignored }), typed)
		if file then jot.open(file.path) end
	end,
}

-- any other word is a part of the name of a file
jot.command("find", function(arg)
	local name, typed = arg:match("^(%S+)%s*(.*)$")
	if parts[name] then parts[name](typed, opts) else parts.files(arg) end
end)

local saved = opts.themes and jot.read(opts.themes .. "/.last")
if saved then pcall(jot.theme, saved) end

return M
