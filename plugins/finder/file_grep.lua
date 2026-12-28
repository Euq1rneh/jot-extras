-- :find file_grep finds text only in the file that is open, also what is not saved yet
return function(typed)
	local buf = jot.buf()
	local hit = require("finder").pick("Find in File", jot.lines(buf:text()), typed, { buf = buf })
	if hit then
		local first = hit.matches[1]          -- none when nothing was typed
		buf:go(hit.n, first and first[1])
	end
end
