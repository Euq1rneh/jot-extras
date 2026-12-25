local Module = {}

local git_path = nil

function Module.setup(opts)
	git_path = opts.program or "git"
end

function Module.get_branch()
	local result = jot.run({git_path, "branch", "--show-current"})
	
	if result.code ~= 0 then 
		return nil, result.err 
	end
	
	return (result.out:gsub("%s+$", ""))
end

function Module.get_commits()
	if result.code ~= 0 then return nil, result.err end
	return result.out
end

function Module.get_commits()
	local result = jot.run({git_path, "log", "--graph", "--format=%x09%h%x09%p%x09%s"})
	
	if result.code ~= 0 then 
		return nil
	end
	
	return result.out
end

function Module.get_status()
	local result = jot.run({ git_path, "status", "--porcelain", "--no-renames", "-z" })
	if result.code ~= 0 then 
		return nil, result.err 
	end

	local staged, unstaged = {}, {}
	for first, second, path in result.out:gmatch("(.)(.) ([^\0]+)\0") do
		if first ~= " " and first ~= "?" then
			staged[#staged + 1] = { kind = first, path = path }
		end
		if second ~= " " then
			unstaged[#unstaged + 1] = { kind = second, path = path }
		end
	end
	return staged, unstaged
end


function Module.stage(path)
	return jot.run({ git_path, "add", "-A", "--", ":(top,literal)" .. path })
end

function Module.unstage(path)
	return jot.run({ git_path, "reset", "-q", "--", ":(top,literal)" .. path })
end

function Module.commit(summary, description)
	local result = jot.run({git_path, "commit", "-m", summary, "-m", description})
	if result.code ~= 0 then 
		return result.err
	end
	
	return 0
end

function Module.push()
	local result = jot.run({git_path, "push"})
	if result.code ~= 0 then 
		return result.err
	end
	
	return 0
end

return Module