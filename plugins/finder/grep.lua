-- :find grep finds text in all files of the project while you type, like live_grep of Telescope.
return function(typed, opts)
	local hit = require("finder").pick("Live Grep", jot.grep({ hidden = opts.hidden, ignored = opts.ignored }), typed)
	if hit then jot.open(hit.path, hit.line, hit.col) end
end
