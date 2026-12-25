local Module = {}

local git_path = nil

function Module.setup(opts)
	git_path = opts.program or "git"
end

function Module.get_name()
	local result = jot.run({ git_path, "rev-parse", "--show-toplevel" })
	if result.code ~= 0 then return nil, result.err end
	return result.out:match("([^/\r\n]+)[\r\n]*$")
end

function Module.get_remote_name()
	local result = jot.run({ git_path, "remote", "get-url", "origin" })
	if result.code ~= 0 then return nil, result.err end      -- no origin
	return (result.out:gsub("%s+$", ""):gsub("%.git$", ""):match("([^/:]+)$"))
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
	local result = jot.run({ git_path, "status", "--porcelain", "--no-renames", "-uall" ,"-z" })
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

function Module.get_diff(file, staged)
	local result
	if file.kind == "?" then                 -- a new file: Git has nothing to compare it with
		local top = jot.run({ git_path, "rev-parse", "--show-toplevel" }).out:gsub("[\r\n]+$", "")
		result = jot.run({ git_path, "-C", top, "diff", "--no-index", "--", "/dev/null", file.path })
		if result.code > 1 then return nil, result.err end      -- 1 only means "different" here
	else
		local args = { git_path, "diff", "--no-ext-diff", "--", ":(top,literal)" .. file.path }
		if staged then table.insert(args, 3, "--cached") end
		result = jot.run(args)
		if result.code ~= 0 then return nil, result.err end
	end
	return result.out
end

return Module