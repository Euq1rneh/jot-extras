local Module = {}

local git_path = nil

function Module.setup(opts)
	git_path = opts.program or "git"
end

-- runs Git and returns 0, or what it said when it failed and the files that it names: those that stand in its way
local function try(...)
	local result = jot.run({ git_path, ... })
	if result.code ~= 0 then
		local said, files = result.err .. result.out, {}
		for path in said:gmatch("\n\t([^\r\n]+)") do files[#files + 1] = path end
		return (said:gsub("%s+", " ")), files
	end
	
	return 0
end

function Module.get_branch()
	local result = jot.run({git_path, "branch", "--show-current"})
	
	if result.code ~= 0 then 
		return nil, result.err 
	end
	
	return (result.out:gsub("%s+$", ""))
end

function Module.get_commits()
	local result = jot.run({git_path, "log", "--graph", "--format=%x09%h%x09%p%x09%s"})
	
	if result.code ~= 0 then 
		return nil
	end
	
	return result.out
end

-- the commits that were fetched but not pulled yet: { hash, summary } of each one
function Module.get_unpulled()
	local list = {}
	local result = jot.run({ git_path, "log", "--format=%h%x09%s", "HEAD..@{upstream}", "--" })
	if result.code ~= 0 then return list end   -- the branch is not on a server
	for hash, summary in result.out:gmatch("(%x+)\t([^\r\n]*)") do
		list[#list + 1] = { hash = hash, summary = summary }
	end
	return list
end

-- what a commit has changed. For a merge, that is what it brought into the branch
function Module.get_commit(hash)
	local result = jot.run({ git_path, "show", "--no-ext-diff", "-m", "--first-parent", "--date=format:%d-%m-%y %H:%M", "--format=%an, %ad%n%n%B", hash, "--" })
	if result.code ~= 0 then return nil, result.err end
	return result.out
end

function Module.get_status()
	local result = jot.run({ git_path, "status", "--porcelain", "--no-renames", "-uall" ,"-z" })
	if result.code ~= 0 then 
		return nil, result.err 
	end

	local staged, unstaged = {}, {}
	for first, second, path in result.out:gmatch("(.)(.) ([^\0]+)\0") do
		local both = first .. second
		if both:find("U") or both == "AA" or both == "DD" then      -- a conflict
			unstaged[#unstaged + 1] = { kind = "U", path = path }
		else
			if first ~= " " and first ~= "?" then
				staged[#staged + 1] = { kind = first, path = path }
			end
			if second ~= " " then
				unstaged[#unstaged + 1] = { kind = second, path = path }
			end
		end
	end
	return staged, unstaged
end


function Module.stage(path)
	return try("add", "-A", "--", ":(top,literal)" .. path)
end

function Module.unstage(path)
	return try("reset", "-q", "--", ":(top,literal)" .. path)
end

function Module.commit(summary, description)
	return try("commit", "-m", summary, "-m", description)
end

function Module.push()
	return try("push")
end

function Module.fetch()
	-- without a server Git does nothing and says nothing
	if jot.run({ git_path, "remote" }).out == "" then return "this repository has no server" end
	return try("fetch", "-q")
end

function Module.pull()
	return try("pull", "-q", "--no-rebase", "--no-edit")
end

function Module.merge(branch)
	return try("merge", "--no-edit", branch)
end

function Module.abort_merge()
	return try("merge", "--abort")
end

function Module.is_merging()
	return try("rev-parse", "-q", "--verify", "MERGE_HEAD") == 0
end

-- how many commits there are to push and to pull, or nil when the branch is not on a server
function Module.get_ahead_behind()
	local result = jot.run({ git_path, "rev-list", "--left-right", "--count", "HEAD...@{upstream}" })
	if result.code ~= 0 then return nil end
	return result.out:match("(%d+)%s+(%d+)")
end

-- the branches that have something to merge, also those of the server
function Module.get_unmerged_branches()
	local result = jot.run({ git_path, "branch", "-a", "--no-merged", "HEAD", "--format=%(if)%(symref)%(then)%(else)%(refname:short)%(end)" })
	if result.code ~= 0 then return nil, result.err end

	local branches = {}
	for name in result.out:gmatch("[^\r\n]+") do branches[#branches + 1] = name end
	return branches
end

-- what a merge of this branch would do, without doing it:
--     count      how many commits it brings, and commits: the newest of them
--     conflicts  the files that would have conflicts, or nil when this Git cannot tell (it is older than 2.38)
function Module.preview_merge(branch)
	local range = "HEAD.." .. branch
	local count = jot.run({ git_path, "rev-list", "--count", range, "--" }).out:match("%d+")
	local info = { count = math.tointeger(count) or 0, commits = {} }
	for line in jot.run({ git_path, "log", "-n", "5", "--format=%h %s", range, "--" }).out:gmatch("[^\r\n]+") do
		info.commits[#info.commits + 1] = line
	end

	local result = jot.run({ git_path, "merge-tree", "--write-tree", "--name-only", "--no-messages", "-z", "HEAD", branch })
	if result.code == 0 or result.code == 1 then
		info.conflicts = {}
		local first = true                     -- the first one is not a file but the number of the result
		for name in result.out:gmatch("[^\0]+") do
			if not first and name:find("%S") then info.conflicts[#info.conflicts + 1] = name end
			first = false
		end
	end
	return info
end

-- true when the server has commits that were not fetched yet. Asks the server, but changes nothing here
function Module.is_outdated()
	local info = jot.run({ git_path, "for-each-ref", "--format=%(upstream:remotename)%09%(upstream:remoteref)%09%(upstream)", "refs/heads/" .. (Module.get_branch() or "") })
	local remote, theirs, ours = info.out:match("^([^\t\r\n]+)\t([^\t]+)\t([^\r\n]+)")
	if not remote or remote == "." then return false end

	-- not interactive: it must not ask for a password by itself
	local server = jot.run({ git_path, "-c", "credential.interactive=false", "ls-remote", remote, theirs }).out:match("^%x+")
	local here = jot.run({ git_path, "rev-parse", ours }).out:match("^%x+")
	return server ~= nil and server ~= here
end

-- the top folder of the repository
function Module.get_top()
	local result = jot.run({ git_path, "rev-parse", "--show-toplevel" })
	if result.code ~= 0 then return nil, result.err end
	return (result.out:gsub("[\r\n]+$", ""))
end

-- the first line of the message that Git has written for this merge
function Module.get_merge_message()
	local path = jot.run({ git_path, "rev-parse", "--git-path", "MERGE_MSG" }).out:gsub("[\r\n]+$", "")
	local text = jot.read(path)
	return text and text:match("^[^\r\n]+") or "Merge"
end

function Module.finish_merge()
	return try("commit", "--no-edit", "--cleanup=strip")
end

-- the version of a file with a conflict: "ours" or "theirs". nil when that side has deleted it
function Module.get_version(path, side)
	local result = jot.run({ git_path, "show", (side == "ours" and ":2:" or ":3:") .. path })
	if result.code ~= 0 then return nil end
	return result.out
end

-- makes the whole file that of one side
function Module.take_version(path, side)
	return try("checkout", "--" .. side, "--", ":(top,literal)" .. path)
end

function Module.delete(path)
	return try("rm", "-q", "-f", "--", ":(top,literal)" .. path)
end

-- a file that was staged is a conflict again
function Module.unresolve(path)
	return try("-C", Module.get_top(), "update-index", "--unresolve", "--", path)
end

function Module.get_diff(file, staged)
	local result
	if file.kind == "?" then                 -- a new file: Git has nothing to compare it with
		result = jot.run({ git_path, "-C", Module.get_top(), "diff", "--no-index", "--", "/dev/null", file.path })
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
