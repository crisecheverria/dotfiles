-- Fuzzy `:find` completion backed by `fd` (falls back to `find`).
-- Contributes: options (sets `findfunc`).
-- Uses vim.fn.matchfuzzy for ranking. Disable to get the built-in
-- literal-match `:find` behavior back.

-- `fd` prints cwd-relative paths with no prefix and skips hidden files and
-- .gitignore'd paths by default. The `find` fallback has none of that, so it
-- spells out the parts that matter: `-name '.?*'` prunes dot-dirs and
-- dot-files (the `?` keeps it from matching the `.` start point and pruning
-- the whole walk), node_modules is pruned by name, and the leading `./` is
-- stripped below so both backends return the same paths.
local FD = { "fd", "--type", "file" }
local FIND = {
	"find",
	".",
	"(",
	"-name",
	".?*",
	"-o",
	"-name",
	"node_modules",
	")",
	"-prune",
	"-o",
	"-type",
	"f",
	"-print",
}

local function warn(msg)
	-- Returning the failure text as candidates (systemlist's old behavior)
	-- would put shell errors in the `:find` completion menu.
	vim.notify("findfunc: " .. msg, vim.log.levels.WARN)
	return {}
end

function _G.CustomFind(arg, _)
	local cmd = vim.fn.executable("fd") == 1 and FD or FIND
	if vim.fn.executable(cmd[1]) ~= 1 then
		-- vim.system raises ENOENT on a missing binary, and an error thrown
		-- out of findfunc breaks `:find` completion outright.
		return warn(cmd[1] .. " not found on PATH")
	end

	local out = vim.system(cmd, { text = true }):wait()
	if out.code ~= 0 then
		return warn(("%s exited %d: %s"):format(cmd[1], out.code, vim.trim(out.stderr or "")))
	end

	local files = {}
	for line in vim.gsplit(out.stdout or "", "\n", { trimempty = true }) do
		files[#files + 1] = (line:gsub("^%./", ""))
	end

	if #arg == 0 then
		return files
	end
	return vim.fn.matchfuzzy(files, arg)
end

return {
	options = {
		findfunc = "v:lua.CustomFind",
	},
}
