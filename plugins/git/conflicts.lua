-- Finds the conflicts in a text, which Git marks like this, and puts one version in their place:
--     <<<<<<< HEAD
--     yours
--     =======
--     theirs
--     >>>>>>> branch
local Module = {}

-- gives the lines of the text, and its conflicts: { from, to, ours = lines, theirs = lines, name = the other branch }
function Module.find(text)
	local lines, found = {}, {}
	local now, side                                      -- the conflict we are in, and where its lines go
	for line in (text .. "\n"):gmatch("(.-)\n") do       -- the \r of Windows stays in the line
		lines[#lines + 1] = line
		if line:find("^<<<<<<< ") then
			now = { from = #lines, ours = {}, theirs = {} }
			side = now.ours
		elseif now and side == now.ours and line:find("^||||||| ") then
			side = {}                                    -- the old text, which some settings of Git add
		elseif now and side ~= now.theirs and line:find("^=======\r?$") then
			side = now.theirs
		elseif now and side == now.theirs and line:find("^>>>>>>> ") then
			now.to, now.name = #lines, line:match("^>>>>>>> ([^\r]*)")
			found[#found + 1] = now
			now = nil
		elseif now then
			side[#side + 1] = line
		end
	end
	return lines, found
end

-- the text with one conflict replaced; keep is "ours", "theirs" or "both"
function Module.solve(lines, conflict, keep)
	local out = table.move(lines, 1, conflict.from - 1, 1, {})
	if keep ~= "theirs" then table.move(conflict.ours, 1, #conflict.ours, #out + 1, out) end
	if keep ~= "ours" then table.move(conflict.theirs, 1, #conflict.theirs, #out + 1, out) end
	table.move(lines, conflict.to + 1, #lines, #out + 1, out)
	return table.concat(out, "\n")
end

-- up to `count` lines before and after a conflict, but nothing of the conflicts next to it
function Module.around(lines, list, at, before, after)
	local c, last = list[at], list[at - 1]
	local from = math.max(c.from - before, last and last.to + 1 or 1)
	local to = math.min(c.to + after, list[at + 1] and list[at + 1].from - 1 or #lines)
	return table.move(lines, from, c.from - 1, 1, {}), table.move(lines, c.to + 1, to, 1, {})
end

-- which lines of two versions only one of them has: two tables with true at the number of such a line
function Module.compare(a, b)
	local only_a, only_b = {}, {}
	for i = 1, #a do only_a[i] = true end
	for i = 1, #b do only_b[i] = true end
	if #a * #b > 250000 then return only_a, only_b end

	-- same[i][j]: how many lines the rest of a from i and the rest of b from j have in common
	local same = { [#a + 1] = {} }
	for j = 1, #b + 1 do same[#a + 1][j] = 0 end
	for i = #a, 1, -1 do
		same[i] = { [#b + 1] = 0 }
		for j = #b, 1, -1 do
			same[i][j] = a[i] == b[j] and same[i + 1][j + 1] + 1 or math.max(same[i + 1][j], same[i][j + 1])
		end
	end
	local i, j = 1, 1
	while i <= #a and j <= #b do
		if a[i] == b[j] then
			only_a[i], only_b[j] = nil, nil
			i, j = i + 1, j + 1
		elseif same[i + 1][j] >= same[i][j + 1] then
			i = i + 1
		else
			j = j + 1
		end
	end
	return only_a, only_b
end

return Module
