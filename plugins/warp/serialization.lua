local M = {}

function M.serialize(warps)
    local lines = {}
    for _, w in ipairs(warps) do
		lines[#lines + 1] = "warp " .. w["path"]
		lines[#lines + 1] = "name " .. w["name"]
		for _, filepath in ipairs(w["files"]) do
			lines[#lines + 1] = "file ".. filepath
		end
		lines[#lines + 1] = "slot " .. w["slot"]
    end
    return table.concat(lines, "\n")
end

function M.deserialize(str)
    local warps = {}
	-- Save file format
	-- warp /foo/bar        (slot 1)
	-- name foobar
	-- file /a/b/c
	-- file /foo/b/d
	-- slot 1
	-- warp foofoo/bar		(slot 3)
	-- name foofoo/bar
	-- file foofoo/bar/bar  
	-- slot 3
	--
	-- older files have no slot lines, there the slot is the position
	-- and a line "empty" stands for a free slot
	
	local current_index = 0
	local warp = nil
    for line in str:gmatch("[^\r\n]+") do	
		local keyword, rest = line:match("^(%S+) ?(.*)$")
		
		-- process keywords
		if keyword == "warp" then
			current_index = current_index + 1
			warp = {}
			table.insert(warps, warp)
			warp["slot"] = current_index
			warp["path"] = rest
			warp["name"] = rest -- default behavior
			warp["files"] = {}
		elseif keyword == "name" then
			if warp == nil then
				error("Cannot assign files to a missing warp. Line -> ".. line)
				return nil
			end
			warp["name"] = rest
		elseif keyword == "file" then
			if warp == nil then
				error("Cannot assign files to a missing warp. Line -> ".. line)
				return nil
			end
			table.insert(warp["files"], rest)
		elseif keyword == "slot" then
			if warp == nil or not tonumber(rest) then
				error("Cannot assign the slot. Line -> ".. line)
				return nil
			end
			warp["slot"] = tonumber(rest)
		elseif keyword == "empty" then
			warp = nil
			current_index = current_index + 1
		else
			error("Could not deserialize line ".. (current_index > 0 and current_index or 1) .." -> ".. line)
			return nil
		end
    end
	
	return warps
end

return M