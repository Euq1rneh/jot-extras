local Module = {}

local shapes = { ["*"] = "●", ["|"] = "│", ["/"] = "╱", ["\\"] = "╲", ["_"] = "─" }
local lanes = { "#50fa7b", "#ff79c6", "#8be9fd", "#ffb86c", "#bd93f9", "#f1fa8c" }

function Module.rows(log)
	local rows = {}
	local width = 7                                      -- how long the hashes are
	for line in log:gmatch("[^\r\n]+") do
		local tree, hash, parents, summary = line:match("^(.-)\t(.-)\t(.-)\t(.*)$")
		if hash then width = #hash end
		local row = { text = (hash or (" "):rep(width)) .. "  ", colors = {}, hash = hash }
		if hash then row.colors[1] = { 1, #hash, "keyword" } end

		local merge = parents and parents:find(" ")      -- two parents: a merge
		local pos = 0
		for c in (tree or line):gmatch(".") do
			pos = pos + 1
			local from = #row.text + 1
			row.text = row.text .. (c == "*" and merge and "◎" or shapes[c] or c)
			if c ~= " " then
				row.colors[#row.colors + 1] = { from, #row.text, lanes[(pos - 1) // 2 % #lanes + 1] }
			end
		end
		row.text = row.text .. (summary or "")
		rows[#rows + 1] = row
	end
	return rows
end

function Module.draw(w, rows)
	local lines = {}
	for i, row in ipairs(rows) do lines[i] = row.text end
	w:set(lines)
	for i, row in ipairs(rows) do
		for _, c in ipairs(row.colors) do w:color(i, c[1], c[2], c[3]) end
	end
end

return Module