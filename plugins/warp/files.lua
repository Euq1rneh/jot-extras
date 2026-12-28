local M = {}


function M.get_open_files()
	local files = {}
	for _, buf in ipairs(jot.bufs()) do
		if buf.path then files[#files + 1] = buf.path end      -- skips buffers without a file
	end
	return files
end


return M