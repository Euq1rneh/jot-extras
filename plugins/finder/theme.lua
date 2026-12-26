-- :find themes picks a theme and applies it
return function(typed, opts)
	if not opts.themes then error("set the themes folder in settings.lua when initializing the plugin", 0) end
	local item = require("finder").pick("Themes", jot.files({ cwd = opts.themes, ignored = true }), typed, { preview = false })
	if not item then return end
	jot.theme(item.path)
	jot.write(opts.themes .. "/.last", item.path)      -- for the next start
end